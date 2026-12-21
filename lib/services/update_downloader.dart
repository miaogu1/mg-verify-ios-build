import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';

/// 应用内更新：下载 APK 到本地缓存目录，再调用原生安装。
/// 全程不跳浏览器，直接在应用内完成下载与安装。
class UpdateDownloader {
  UpdateDownloader._();

  static final UpdateDownloader instance = UpdateDownloader._();

  /// 与 MainActivity 中注册的原生通道一致
  static const MethodChannel _channel = MethodChannel('cookieweb_update');

  /// 下载完成但校验发现安装包不完整（灰包）时抛出。
  /// 该异常可重试：文件已下载大部分，续传可补上缺失的尾部。
  static const String incompleteMsg = '安装包不完整，请重新下载';

  /// 下载 APK 并拉起系统安装界面。
  /// [urls] 候选直链列表（如「更新链接」「外部更新链接」），逐个尝试，
  /// 第一个能下载到真实 APK 的即用于安装，避免后台只更新了其中一个链接。
  /// [onProgress] 回调累计下载进度 0~1（断点续传时不会回退，始终单调递增）。
  ///
  /// 容错策略：
  ///   - 网络类错误（连接断开/超时）自动重试最多 [maxRetries] 次，
  ///     第 2 次起断点续传（服务器支持 Range 时从断点继续），不立即判定链接不可用。
  ///   - HTTP 4xx / 下载内容不是 APK 才判定「链接不可用」，换下一个候选。
  /// 返回安装状态字符串：
  ///   - "OK"                   已拉起系统安装器
  ///   - "NEED_PERMISSION"      需要先开启「安装未知应用」权限
  ///   - "NEED_STORAGE_PERMISSION" 需要先开启「所有文件访问」权限（Android 11+）
  ///   - "MANUAL_OPEN"          直接安装失败，已回退手动打开（系统选择器）
  /// 全部失败抛异常由调用方提示。
  static Future<String> downloadAndInstall(
    List<String> urls, {
    void Function(double progress)? onProgress,
    int maxRetries = 4,
  }) async {
    // 去重并过滤空值
    final candidates = <String>[];
    for (final u in urls) {
      final t = u.trim();
      if (t.isNotEmpty && !candidates.contains(t)) candidates.add(t);
    }
    if (candidates.isEmpty) {
      throw Exception('没有可用的下载链接');
    }

    // Android 上 Directory.systemTemp 即应用缓存目录（/data/user/0/<pkg>/cache）。
    // 下载完成后由原生侧复制到公共「下载」目录（用户可见），再拉起系统安装器。
    final dir = Directory.systemTemp;
    final file = File('${dir.path}/cookieweb_update.apk');

    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 20),
        receiveTimeout: const Duration(minutes: 10),
        followRedirects: true,
        maxRedirects: 5,
        // 部分网盘/下载站需要浏览器 UA 才放行
        headers: {
          'User-Agent':
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
                  '(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
        },
      ),
    );
    try {
      String? lastError;
      for (final url in candidates) {
        // 每个链接最多重试 maxRetries 次（网络类错误才重试）
        for (var attempt = 0; attempt < maxRetries; attempt++) {
          try {
            final status = await _downloadOnce(
              dio,
              url,
              file,
              onProgress,
              resume: attempt > 0,
            );
            // 下载完成并成功拉起安装（返回安装状态）
            return status;
          } on DioException catch (e) {
            // 网络类错误：可重试（连接断开、超时等）
            final isNetwork = e.type == DioExceptionType.connectionTimeout ||
                e.type == DioExceptionType.receiveTimeout ||
                e.type == DioExceptionType.sendTimeout ||
                e.type == DioExceptionType.connectionError ||
                e.type == DioExceptionType.unknown;
            if (isNetwork) {
              if (attempt < maxRetries - 1) {
                lastError = '网络不稳定，下载中断，正在重试...';
                // 指数退避：2s / 4s / 6s
                await Future.delayed(Duration(seconds: 2 * (attempt + 1)));
                continue;
              }
              lastError = '网络不稳定，下载中断，请检查网络后重试';
              break;
            }
            // HTTP 状态错误：4xx 判定链接不可用，换下一个候选
            if (e.response != null) {
              final status = e.response!.statusCode ?? 0;
              if (status >= 400 && status < 500) {
                lastError = '链接不可用，请使用外部下载';
                break;
              }
            }
            lastError = '下载失败，请稍后重试';
            break;
          } on IncompleteApkException {
            // 安装包不完整（灰包）：文件已下载大部分，续传补上缺失尾部，
            // 视为可重试，不立即放弃。
            if (attempt < maxRetries - 1) {
              lastError = '安装包不完整，正在补齐...';
              await Future.delayed(Duration(seconds: 1));
              continue;
            }
            lastError = UpdateDownloader.incompleteMsg;
            break;
          } catch (e) {
            // 业务异常（链接不可用 / 安装包为空等），直接透传提示
            lastError = e.toString();
            break;
          }
        }
      }
      throw Exception(lastError ?? '下载失败');
    } finally {
      dio.close(force: true);
    }
  }

  /// 下载单个链接到文件；[resume] 为 true 时尝试断点续传。
  /// 返回安装状态字符串（同 [downloadAndInstall]）：
  ///   - "OK"                   已拉起系统安装器
  ///   - "NEED_PERMISSION"      需要先开启「安装未知应用」权限
  ///   - "NEED_STORAGE_PERMISSION" 需要先开启「所有文件访问」权限（Android 11+）
  ///   - "MANUAL_OPEN"          直接安装失败，已回退手动打开
  /// 下载失败抛异常由外层处理。
  static Future<String> _downloadOnce(
    Dio dio,
    String url,
    File file,
    void Function(double)? onProgress, {
    bool resume = false,
  }) async {
    // 首次下载前清掉旧文件
    if (!resume && file.existsSync()) file.deleteSync();

    // 断点续传：已有部分文件时，从断点继续
    final existingSize = resume && file.existsSync() ? file.lengthSync() : 0;

    var resp = await dio.download(
      url,
      file.path,
      fileAccessMode:
          existingSize > 0 ? FileAccessMode.append : FileAccessMode.write,
      options: Options(
        headers: {
          if (existingSize > 0) 'Range': 'bytes=$existingSize-',
        },
      ),
      onReceiveProgress: (received, total) {
        if (onProgress == null) return;
        // 累计进度：已下载字节 = 断点前字节 + 本次已收字节
        // 总大小 = 断点前字节 + 本次 Content-Length（206 时即剩余字节）
        if (existingSize > 0) {
          if (total > 0) {
            onProgress((existingSize + received) / (existingSize + total));
          }
        } else if (total > 0) {
          onProgress(received / total);
        }
      },
    );

    // 服务器忽略 Range 返回 200 全量内容时，append 会把全量追加到已有文件
    // 后面导致文件损坏，需删除后从头重新下载。
    if (existingSize > 0 && resp.statusCode == 200) {
      if (file.existsSync()) file.deleteSync();
      resp = await dio.download(
        url,
        file.path,
        onReceiveProgress: (received, total) {
          if (total > 0 && onProgress != null) {
            onProgress(received / total);
          }
        },
      );
    }

    if (!file.existsSync() || file.lengthSync() == 0) {
      throw Exception('下载失败：安装包为空');
    }
    // 校验是否为真正的 APK（ZIP 魔数 PK）。若拿到的是 HTML/JSON 错误页
    // （如网盘分享页、404 提示），说明不是直链。
    if (!_isApk(file)) {
      throw Exception('链接不可用，请使用外部下载');
    }
    // 完整性校验：防止下载到截断的「灰包」（开头正常但内容缺失）。
    // 完整 APK 必须以 EOCD 结尾，且中央目录完整落在文件内。
    if (!_isCompleteApk(file)) {
      throw IncompleteApkException();
    }
    final status = await _channel.invokeMethod<String>('installApk', {
      'path': file.path,
    });
    return status ?? 'OK';
  }

  /// 安装已下载好的安装包（无需重新下载）。
  /// 用于用户开启「安装未知应用」权限后点击「继续安装」。
  /// 返回安装状态字符串（同 [downloadAndInstall]）。
  static Future<String> installDownloaded() async {
    final dir = Directory.systemTemp;
    final file = File('${dir.path}/cookieweb_update.apk');
    if (!file.existsSync() || file.lengthSync() == 0) {
      throw Exception('安装包不存在，请重新下载');
    }
    final status = await _channel.invokeMethod<String>('installApk', {
      'path': file.path,
    });
    return status ?? 'OK';
  }

  /// 判断文件是否为 APK：以 ZIP 魔数 "PK\x03\x04" 开头。
  static bool _isApk(File file) {
    try {
      final raf = file.openSync(mode: FileMode.read);
      try {
        final head = raf.readSync(4);
        return head.length == 4 &&
            head[0] == 0x50 && // P
            head[1] == 0x4B && // K
            head[2] == 0x03 &&
            head[3] == 0x04;
      } finally {
        raf.closeSync();
      }
    } catch (_) {
      return false;
    }
  }

  /// 完整性校验：检测下载是否被截断（灰包）。
  /// 完整 ZIP/APK 的末尾必然存在 EOCD（End Of Central Directory，
  /// 签名 "PK\x05\x06"，最小 22 字节）。截断的文件尾部没有 EOCD，
  /// 或中央目录偏移+大小超出文件长度，即判定为不完整。
  static bool _isCompleteApk(File file) {
    try {
      final raf = file.openSync(mode: FileMode.read);
      try {
        final fileLen = raf.lengthSync();
        if (fileLen < 22) return false; // 小于最小 EOCD 长度，必然不完整

        // EOCD 位于文件末尾，最多 22 + 65535（注释区）字节，倒序查找签名
        final maxScan = fileLen < (22 + 65535) ? fileLen : (22 + 65535);
        final scanStart = fileLen - maxScan;
        raf.setPositionSync(scanStart);
        final tail = raf.readSync(maxScan);

        // 从后往前找 "PK\x05\x06"
        int eocd = -1;
        for (var i = tail.length - 22; i >= 0; i--) {
          if (tail[i] == 0x50 &&
              tail[i + 1] == 0x4B &&
              tail[i + 2] == 0x05 &&
              tail[i + 3] == 0x06) {
            eocd = i;
            break;
          }
        }
        if (eocd < 0) return false; // 找不到 EOCD，截断了

        // 解析 EOCD 字段（小端）：
        //   offset 10: 中央目录条目数(2B)
        //   offset 12: 中央目录大小(4B)
        //   offset 16: 中央目录起始偏移(4B)
        final cdSize = _leUint32(tail, eocd + 12);
        final cdOffset = _leUint32(tail, eocd + 16);

        // 中央目录必须完整落在文件内（允许 EOCD 后跟少量注释）
        return cdOffset + cdSize <= fileLen;
      } finally {
        raf.closeSync();
      }
    } catch (_) {
      return false;
    }
  }

  /// 读取小端序 4 字节无符号整数。
  static int _leUint32(List<int> bytes, int offset) {
    if (offset + 4 > bytes.length) return 0;
    return bytes[offset] |
        (bytes[offset + 1] << 8) |
        (bytes[offset + 2] << 16) |
        (bytes[offset + 3] << 24);
  }
}

/// 安装包不完整（灰包）异常：下载完成但校验发现文件被截断。
class IncompleteApkException implements Exception {
  const IncompleteApkException();

  @override
  String toString() => UpdateDownloader.incompleteMsg;
}
