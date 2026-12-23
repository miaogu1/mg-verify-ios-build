package com.cookieweb.cookieweb_app

import android.content.ComponentName
import android.Manifest
import android.content.pm.PackageManager
import androidx.core.content.ContextCompat
import android.content.ContentValues
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.provider.Settings
import android.text.TextUtils
import android.util.Base64
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterFragmentActivity() {

    private val CHANNEL = "cookieweb_save"
    private val UPDATE_CHANNEL = "cookieweb_update"
    private val INJECT_CHANNEL = "cookieweb_apkinject"
    private var channel: MethodChannel? = null
    private var injectChannel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .apply {
                setMethodCallHandler { call, result ->
                    when (call.method) {
                        "getAppVersion" -> result.success(packageManager.getPackageInfo(packageName, 0).versionName)
                        "getPhotoAccess" -> result.success(photoAccess())
                        "saveImage" -> saveImage(call, result)
                        "launchScheme" -> launchScheme(call, result)
                        "launchQQLogin" -> launchQQLogin(call, result)
                        "getPublicDir" -> getPublicDir(call, result)
                        "openFile" -> openFile(call, result)
                        "isAccessibilityEnabled" -> isAccessibilityEnabled(call, result)
                        "openAccessibilitySettings" -> openAccessibilitySettings(call, result)
                        "isAllFilesAccessGranted" -> isAllFilesAccessGranted(call, result)
                        "openAllFilesAccessSettings" -> openAllFilesAccessSettings(call, result)
                        else -> result.notImplemented()
                    }
                }
            }
        // 应用内更新安装通道
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, UPDATE_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "installApk" -> installApk(call, result)
                    else -> result.notImplemented()
                }
            }
        // APK 注入通道：把目标 APK 交给内置 Java 注入器生成「注入版」APK
        injectChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, INJECT_CHANNEL)
            .apply {
                setMethodCallHandler { call, result ->
                    when (call.method) {
                        "injectApk" -> injectApk(call, result)
                        else -> result.notImplemented()
                    }
                }
            }
    }

    /// 浏览器授权后的唤醒通知；Flutter 使用本地任务凭证向服务端领取结果。
    /// 深链中的参数不作为登录凭据。
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleDeepLink(intent)
    }

    override fun onResume() {
        super.onResume()
        handleDeepLink(intent)
    }

    private fun handleDeepLink(intent: Intent?) {
        val data = intent?.data ?: return
        if (data.scheme == "yzwendan" && data.host == "qqlogin") {
            val code = data.getQueryParameter("code") ?: ""
            val state = data.getQueryParameter("state") ?: ""
            // Consume this wake-up once; subsequent resumes must not replay it.
            intent.data = null
            channel?.invokeMethod(
                "qqLoginResult",
                mapOf("code" to code, "state" to state)
            )
        }
    }

    private fun photoAccess(): String {
        fun granted(permission: String) =
            ContextCompat.checkSelfPermission(this, permission) == PackageManager.PERMISSION_GRANTED
        val readImages = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU)
            Manifest.permission.READ_MEDIA_IMAGES else Manifest.permission.READ_EXTERNAL_STORAGE
        return when {
            granted(readImages) -> "full"
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE &&
                granted(Manifest.permission.READ_MEDIA_VISUAL_USER_SELECTED) -> "selected"
            else -> "denied"
        }
    }

    /// 检测本应用的无障碍服务是否已开启。
    /// 返回 true/false。供 Flutter 在「一键对接」前判定是否需要引导授权。
    private fun isAccessibilityEnabled(call: MethodCall, result: MethodChannel.Result) {
        val enabled = isMyAccessibilityEnabled()
        result.success(enabled)
    }

    private fun isMyAccessibilityEnabled(): Boolean {
        val expected = ComponentName(packageName, "$packageName.CookieAccessibilityService").flattenToString()
        var enabled = false
        try {
            val enabledServices = Settings.Secure.getString(
                contentResolver,
                Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES
            )
            if (enabledServices != null) {
                val components = TextUtils.SimpleStringSplitter(':')
                components.setString(enabledServices)
                while (components.hasNext()) {
                    val component = components.next()
                    if (component.equals(expected, ignoreCase = true)) {
                        enabled = true
                        break
                    }
                }
            }
        } catch (_: Exception) {
        }
        return enabled
    }

    /// 打开系统「无障碍」设置页，引导用户开启本应用的无障碍服务。
    /// 部分 ROM 直接跳无障碍列表，部分需先打开设置。
    private fun openAccessibilitySettings(call: MethodCall, result: MethodChannel.Result) {
        try {
            val intent = Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            startActivity(intent)
            result.success(true)
        } catch (e: Exception) {
            result.error("OPEN_FAIL", e.message ?: "无法打开无障碍设置", null)
        }
    }

    /// 用系统原生 API 精确判断「所有文件访问」权限是否已授权（Android 11+）。
    /// 不再靠解析系统描述/翻译后的权限状态来猜，确保有权限时不误报。
    private fun isAllFilesAccessGranted(call: MethodCall, result: MethodChannel.Result) {
        try {
            val granted = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                Environment.isExternalStorageManager()
            } else {
                // Android 10 及以下走普通存储权限，这里统一视为已授权放行
                //（实际读写走原 IEEE_STORAGE 判断）。
                true
            }
            result.success(granted)
        } catch (e: Exception) {
            result.error("CHECK_FAIL", e.message ?: "检查权限失败", null)
        }
    }

    /// 拉起系统「所有文件访问」权限专用设置页（Android 11+ 打开即触发）。
    /// 相比只弹 toast 提示，直接跳到系统设置页让用户一键开启，体验更好。
    private fun openAllFilesAccessSettings(call: MethodCall, result: MethodChannel.Result) {
        val opened = openAllFilesAccessSettings()
        result.success(opened)
    }

    /// 保存 base64 图片到系统相册（Pictures 目录）。
    private fun saveImage(call: MethodCall, result: MethodChannel.Result) {
        val data = call.argument<String>("data") ?: ""
        val name = call.argument<String>("name") ?: "qrcode_${System.currentTimeMillis()}.png"
        try {
            val bytes = Base64.decode(data, Base64.DEFAULT)
            if (bytes.isEmpty()) {
                result.error("EMPTY", "图片数据为空", null)
                return
            }
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, name)
                put(MediaStore.MediaColumns.MIME_TYPE, "image/png")
                put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_PICTURES)
                put(MediaStore.Images.Media.IS_PENDING, 1)
            }
            val uri = contentResolver.insert(
                MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values
            )
            if (uri == null) {
                result.error("SAVE_FAIL", "相册写入失败", null)
                return
            }
            contentResolver.openOutputStream(uri)?.use { it.write(bytes) }
            values.clear()
            values.put(MediaStore.Images.Media.IS_PENDING, 0)
            contentResolver.update(uri, values, null, null)
            result.success("ok")
        } catch (e: Exception) {
            result.error("SAVE_FAIL", e.message ?: "保存失败", null)
        }
    }

    // Pin authorization to Android QQ visible in this runtime. No browser fallback.
    private fun launchQQLogin(call: MethodCall, result: MethodChannel.Result) {
        val uri = Uri.parse(call.argument<String>("url") ?: "")
        if (uri.scheme !in setOf("wtloginmqq", "mqqapi", "mqqopensdkapi")) {
            result.success(false)
            return
        }
        try {
            startActivity(Intent(Intent.ACTION_VIEW, uri).apply {
                setPackage("com.tencent.mobileqq")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            })
            result.success(true)
        } catch (_: Exception) {
            result.success(false)
        }
    }

    /// 用原生 Intent 拉起自定义协议（微信/支付宝/QQ）。
    /// 相比 url_launcher，它直接发系统 Intent，不依赖 canLaunchUrl 预检，
    /// 对 Android 11+ 的包可见性更稳。返回 true 表示已拉起来。
    private fun launchScheme(call: MethodCall, result: MethodChannel.Result) {
        val url = call.argument<String>("url") ?: ""
        if (url.isEmpty()) {
            result.error("EMPTY", "协议为空", null)
            return
        }
        try {
            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url))
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            val pm = packageManager
            // 优先匹配能处理该 scheme 的应用；未声明 queries 时 resolveActivity 可能为 null，
            // 仍尝试直接 startActivity，很多机型仍能唤起。
            val resolveInfo = pm.resolveActivity(intent, 0)
            if (resolveInfo != null) {
                startActivity(intent)
                result.success(true)
                return
            }
            // resolve 不到：仍有应用能接收（例如已声明 scheme 但系统查询受限），尝试直接打开发送。
            try {
                startActivity(intent)
                result.success(true)
            } catch (e: Exception) {
                result.success(false)
            }
        } catch (e: Exception) {
            result.success(false)
        }
    }

    /// 应用内更新：把下载好的 APK 复制到公共「下载」目录（用户可见），
    /// 再用 FileProvider / MediaStore 暴露给系统安装器，拉起系统安装确认页。
    ///
    /// 流程（公司要求，按系统版本向下兼容）：
    ///   1. Android 11+（API 30+）先检查「所有文件访问」权限，未授权则引导用户去设置开启，
    ///      返回 "NEED_STORAGE_PERMISSION" 由 Flutter 提示用户授权后点「继续安装」。
    ///      若系统无此设置页（部分 ROM 拉不起），不阻塞，继续走安装流程。
    ///   2. Android 8+（API 26+）检查「安装未知应用」权限，未授权则引导用户去设置开启，
    ///      返回 "NEED_PERMISSION" 由 Flutter 提示用户授权后点「继续安装」。
    ///      若系统无此设置页（部分 ROM 拉不起），由 Flutter 提示手动到系统设置开启。
    ///   3. Android 7 及以下无需安装权限，直接安装。
    ///   4. 已授权则直接拉起系统安装器，返回 "OK"。
    ///   5. 直接安装失败（无可用安装器）时回退「手动打开」：用系统选择器打开
    ///      文件，让用户自己选打开方式，返回 "MANUAL_OPEN"。
    private fun installApk(call: MethodCall, result: MethodChannel.Result) {
        val path = call.argument<String>("path") ?: ""
        if (path.isEmpty()) {
            result.error("EMPTY", "安装包路径为空", null)
            return
        }
        try {
            val file = File(path)
            if (!file.exists() || file.length() == 0L) {
                result.error("NOT_FOUND", "安装包不存在", null)
                return
            }
            // 1. Android 11+ 需要「所有文件访问」权限：未授权时引导用户去设置开启。
            //    若系统拉不起设置页，不阻塞，继续走安装流程（MediaStore 写公共目录不强制依赖）。
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R &&
                !Environment.isExternalStorageManager()
            ) {
                if (openAllFilesAccessSettings()) {
                    result.success("NEED_STORAGE_PERMISSION")
                    return
                }
            }
            // 2. Android 8+ 需要「安装未知应用」权限：未授权时引导用户去设置开启。
            //    部分 ROM 无此设置页，拉不起则忽略，由 Flutter 提示手动开启。
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                !packageManager.canRequestPackageInstalls()
            ) {
                try {
                    val intent = Intent(
                        Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                        Uri.parse("package:$packageName")
                    )
                    startActivity(intent)
                } catch (_: Exception) {
                    // 部分 ROM 无此设置页，忽略，继续返回 NEED_PERMISSION 由 Flutter 提示
                }
                result.success("NEED_PERMISSION")
                return
            }
            val apkUri = copyToDownloads(file)
            // 3. 直接拉起系统安装器。
            //    必须用 ACTION_INSTALL_PACKAGE（只有系统安装器会处理），
            //    不能用 ACTION_VIEW + apk MIME，否则会被 MT 管理器等文件管理器抢走，
            //    导致跳到文件管理器而不是应用内安装。
            val intent = Intent(Intent.ACTION_INSTALL_PACKAGE).apply {
                setDataAndType(apkUri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                // 标记来自本应用（非未知来源），部分 ROM 依赖此字段放行
                putExtra(Intent.EXTRA_NOT_UNKNOWN_SOURCE, true)
                // 安装完成后回调结果（可选，便于后续提示）
                putExtra(Intent.EXTRA_RETURN_RESULT, true)
            }
            try {
                startActivity(intent)
                result.success("OK")
            } catch (e: Exception) {
                // 4. 直接安装失败：回退手动打开（系统选择器，让用户选打开方式）
                try {
                    val chooser = Intent(Intent.ACTION_VIEW).apply {
                        setDataAndType(apkUri, "*/*")
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    }
                    startActivity(Intent.createChooser(chooser, "选择打开方式"))
                } catch (_: Exception) {}
                result.success("MANUAL_OPEN")
            }
        } catch (e: Exception) {
            result.error("INSTALL_FAIL", e.message ?: "安装失败", null)
        }
    }

    /// 打开「所有文件访问」权限设置页（Android 11+）。
    /// 优先打开本应用的专用设置页，失败时回退到通用设置页。
    /// 返回是否成功拉起设置页（拉不起则调用方不阻塞，继续安装流程）。
    private fun openAllFilesAccessSettings(): Boolean {
        return try {
            val intent = Intent(
                Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION,
                Uri.parse("package:$packageName")
            )
            startActivity(intent)
            true
        } catch (_: Exception) {
            try {
                val intent = Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION)
                startActivity(intent)
                true
            } catch (_: Exception) {
                false
            }
        }
    }

    /// 创建并返回公共「喵咕网络验证/<subDir>」目录的绝对路径（Flutter 下载用）。
    /// 目录不存在则自动创建。创建失败（无权限等）返回错误。
    private fun getPublicDir(call: MethodCall, result: MethodChannel.Result) {
        val subDir = call.argument<String>("subDir") ?: ""
        val dir = getPublicDirFile(subDir)
        if (dir == null) {
            result.error("DIR_FAIL", "目录创建失败", null)
            return
        }
        result.success(dir.absolutePath)
    }

    /// 用系统应用打开文件（根据 MIME 类型），失败回退系统选择器。
    private fun openFile(call: MethodCall, result: MethodChannel.Result) {
        val path = call.argument<String>("path") ?: ""
        if (path.isEmpty()) {
            result.error("EMPTY", "路径为空", null)
            return
        }
        try {
            val file = File(path)
            if (!file.exists()) {
                result.error("NOT_FOUND", "文件不存在", null)
                return
            }
            val uri = FileProvider.getUriForFile(
                this, "$packageName.fileprovider", file
            )
            val mime = getMimeType(path)
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, mime)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            try {
                startActivity(intent)
                result.success(true)
            } catch (e: Exception) {
                // 回退：系统选择器，让用户自己选打开方式
                val chooser = Intent(Intent.ACTION_VIEW).apply {
                    setDataAndType(uri, "*/*")
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
                startActivity(Intent.createChooser(chooser, "选择打开方式"))
                result.success(true)
            }
        } catch (e: Exception) {
            result.error("OPEN_FAIL", e.message ?: "打开失败", null)
        }
    }

    /// 根据文件扩展名推断 MIME 类型。
    private fun getMimeType(path: String): String {
        return when {
            path.endsWith(".zip") -> "application/zip"
            path.endsWith(".jar") -> "application/java-archive"
            path.endsWith(".apk") -> "application/vnd.android.package-archive"
            path.endsWith(".png") -> "image/png"
            path.endsWith(".jpg") || path.endsWith(".jpeg") -> "image/jpeg"
            path.endsWith(".txt") -> "text/plain"
            path.endsWith(".md") -> "text/markdown"
            path.endsWith(".e") -> "application/octet-stream"
            else -> "application/octet-stream"
        }
    }

    /// 创建并返回公共「喵咕网络验证/<subDir>」目录的 File。
    /// 创建失败（无权限等）返回 null。
    private fun getPublicDirFile(subDir: String): File? {
        return try {
            val root = Environment.getExternalStorageDirectory()
            val dir = File(
                root,
                "喵咕网络验证" + if (subDir.isNotEmpty()) "/$subDir" else ""
            )
            if (!dir.exists() && !dir.mkdirs()) return null
            dir
        } catch (e: Exception) {
            null
        }
    }

    /// 把 APK 复制到公共「喵咕网络验证/下载」目录，返回可被系统安装器读取的 URI。
    /// 优先写公共目录（用户可见、可管理）；失败时回退 MediaStore（Download 目录，
    /// 无需权限）；Android 9- 直接写公共目录，失败回退 FileProvider（缓存目录）。
    private fun copyToDownloads(file: File): Uri {
        val fileName = "喵咕网络验证.apk"
        // 优先写公共「喵咕网络验证/下载」目录（用户可见、可管理）
        val publicDir = getPublicDirFile("下载")
        if (publicDir != null) {
            try {
                val dest = File(publicDir, fileName)
                file.copyTo(dest, overwrite = true)
                return FileProvider.getUriForFile(
                    this, "$packageName.fileprovider", dest
                )
            } catch (e: Exception) {
                // 无写权限等：回退 MediaStore / 缓存
            }
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, fileName)
                put(
                    MediaStore.MediaColumns.MIME_TYPE,
                    "application/vnd.android.package-archive"
                )
                put(
                    MediaStore.MediaColumns.RELATIVE_PATH,
                    Environment.DIRECTORY_DOWNLOADS
                )
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }
            val uri = contentResolver.insert(
                MediaStore.Downloads.EXTERNAL_CONTENT_URI, values
            )
            if (uri != null) {
                try {
                    contentResolver.openOutputStream(uri)?.use { out ->
                        file.inputStream().use { it.copyTo(out) }
                    }
                    values.clear()
                    values.put(MediaStore.MediaColumns.IS_PENDING, 0)
                    contentResolver.update(uri, values, null, null)
                    return uri
                } catch (e: Exception) {
                    // 写入失败则删除半成品，回退到 FileProvider
                    try {
                        contentResolver.delete(uri, null, null)
                    } catch (_: Exception) {}
                }
            }
            // 回退：直接暴露缓存目录下的文件
            return FileProvider.getUriForFile(
                this, "$packageName.fileprovider", file
            )
        }
        // Android 9-：写公共 Download 目录，用 FileProvider 暴露
        return try {
            val dir = Environment.getExternalStoragePublicDirectory(
                Environment.DIRECTORY_DOWNLOADS
            )
            if (!dir.exists()) dir.mkdirs()
            val dest = File(dir, fileName)
            file.copyTo(dest, overwrite = true)
            FileProvider.getUriForFile(this, "$packageName.fileprovider", dest)
        } catch (e: Exception) {
            // 无写权限等：回退到缓存目录
            FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
        }
    }

    /// APK 注入：把目标 APK 交给内置 Java 注入器生成「注入版」APK。
    /// arguments 为一张 map（对应 Flutter 传入的对接参数），经桥对象 ApkInjectorBridge 处理：
    ///   inputApk / appId / appKey / noticeId / shopId / heartTime(秒) /
    ///   encryptKey(DH公钥hex) / targetActivity(可空)
    /// 进度经 injectChannel 回推事件 onProgress，结束回 success(输出路径) 或 error。
    private fun injectApk(call: MethodCall, result: MethodChannel.Result) {
        val raw = call.argument<Map<*, *>>("params") ?: emptyMap<Any, Any>()
        val args = raw.entries.associate { it.key.toString() to it.value }
        if ((args["inputApk"] as? String).isNullOrBlank()) {
            result.error("EMPTY", "目标 APK 路径为空", null)
            return
        }
        ApkInjectorBridge.inject(
            applicationContext,
            args,
            onLog = { msg ->
                runOnUiThread { injectChannel?.invokeMethod("onProgress", msg) }
            },
            onSuccess = { path ->
                runOnUiThread { result.success(path) }
            },
            onError = { msg ->
                runOnUiThread {
                    result.error("INJECT_FAIL", msg.ifBlank { "APK 注入失败" }, null)
                }
            },
        )
    }
}
