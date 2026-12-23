package com.cookieweb.cookieweb_app

import android.content.Context
import android.os.Environment
import com.miaugu.injector.engine.ApkInjector
import com.miaugu.injector.engine.Config
import com.miaugu.injector.engine.DexlibRunner
import com.miaugu.injector.engine.InjectCallback
import com.miaugu.injector.engine.InjectionAssets
import java.io.File
import java.io.FileOutputStream

/**
 * APK 注入桥：把独立 Java 注入器（com.miaugu.injector）接进本 App。
 *
 * 它与注入器 App 的 MainActivity 做的事完全一致：
 *   1) 从 assets 解压 baksmali.dex / smali.dex 到私有目录并初始化进程内插件；
 *   2) 用 Flutter 传入的对接参数组装 Config + InjectionAssets（验证 dex + keystore）；
 *   3) 在后台线程调用 ApkInjector.run，通过回调把进度/结果回传给上层。
 */
object ApkInjectorBridge {

    private val lock = Any()
    private var inited = false
    private val running = java.util.concurrent.atomic.AtomicBoolean(false)

    /**
     * 后台执行一次 APK 注入。
     * @param args 与对面对接参数对齐：inputApk / appId / appKey / noticeId / shopId /
     *             heartTime(秒) / encryptKey(DH公钥hex) / targetActivity(可空)
     * @param onLog 进度日志（引擎每步一行）
     * @param onSuccess 注入成功，返回输出 APK 路径
     * @param onError 注入失败，返回错误信息
     */
    fun inject(
        context: Context,
        args: Map<String, Any?>,
        onLog: (String) -> Unit,
        onSuccess: (String) -> Unit,
        onError: (String) -> Unit,
    ) {
        if (!running.compareAndSet(false, true)) {
            onError("已有注入任务正在执行")
            return
        }
        Thread {
            var out: String? = null
            try {
                ensureInit(context)
                out = runInject(context, args, onLog)
            } catch (t: Throwable) {
                // 顶层 message 往往只是包壳（如 apksig 的 "Failed to sign using signer ..."），
                // 真正根因在 cause 链里。展开整条链输出，便于在真机上一击定位。
                val sb = StringBuilder()
                var depth = 0
                var c: Throwable? = t
                while (c != null && depth < 12) {
                    if (sb.isNotEmpty()) sb.append("\n")
                    sb.append("C").append(depth).append(": ")
                        .append(c.javaClass.name).append(": ")
                        .append(c.message?.takeIf { it.isNotBlank() } ?: "(no msg)")
                    c = c.cause
                    depth++
                }
                running.set(false)
                onError(sb.toString())
                return@Thread
            }
            running.set(false)
            onSuccess(out ?: "")
        }.start()
    }

    private fun ensureInit(context: Context) {
        if (inited) return
        synchronized(lock) {
            if (inited) return
            val dir = File(context.filesDir, "toolbin")
            val optDir = File(context.codeCacheDir, "toolopt")
            dir.mkdirs(); optDir.mkdirs()
            val bak = extractAsset(context, "baksmali.dex", File(dir, "baksmali.dex"))
            val sma = extractAsset(context, "smali.dex", File(dir, "smali.dex"))
            DexlibRunner.initAndroidPlugin(bak.absolutePath, sma.absolutePath, optDir.absolutePath)
            inited = true
        }
    }

    private fun extractAsset(context: Context, asset: String, out: File): File {
        val expected = context.assets.open(asset).use { it.readBytes() }
        if (out.exists() && out.readBytes().contentEquals(expected)) {
            check(out.setReadOnly()) { "无法保护注入工具文件：$asset" }
            return out
        }
        // Android 14+ 拒绝加载可写 DEX。先打开文件，再标记只读，再写入可信 assets。
        // 旧版本工具可能已经只读，重新生成文件而不是直接覆盖。
        if (out.exists()) check(out.delete()) { "无法更新注入工具文件：$asset" }
        FileOutputStream(out).use { os ->
            check(out.setReadOnly()) { "无法保护注入工具文件：$asset" }
            os.write(expected)
        }
        return out
    }

    private fun runInject(
        context: Context,
        args: Map<String, Any?>,
        onLog: (String) -> Unit,
    ): String {
        val inputApk = args["inputApk"] as? String ?: throw IllegalArgumentException("目标 APK 路径为空")

        val cfg = Config().apply {
            this.appId = (args["appId"] ?: "").toString()
            this.appKey = (args["appKey"] ?: "").toString()
            this.noticeId = (args["noticeId"] as? Number)?.toInt() ?: 0
            this.shopId = (args["shopId"] as? Number)?.toInt() ?: 0
            val sec = (args["heartTime"] as? Number)?.toInt() ?: 30
            this.heartTime = sec * 1000
            this.heartErrorCount = (args["heartCount"] as? Number)?.toInt() ?: 5
            this.version = args["version"] as? String ?: "1.0.0"
            this.serverPubKey = (args["encryptKey"] ?: "").toString()
            this.targetActivity = (args["targetActivity"] as? String)?.takeIf { it.isNotBlank() } ?: ""
            this.targetApplication = ""
            this.customIconPath = (args["iconPath"] ?: "").toString()
            val server = java.net.URI(args["serverUrl"] as? String ?: throw IllegalArgumentException("服务地址缺失"))
            require(server.scheme == "https" && server.host != null && server.userInfo == null) { "APK 验证服务需要 HTTPS 地址" }
            this.home = server.rawAuthority
            // 输出到公共「喵咕网络验证/对接」，用户可直接读取
            this.outputApk = resolveOutput(inputApk) + ".pending"
        }

        val assets = InjectionAssets().apply {
            this.verifyDex = readAssetBytes(context, "verify_classes2.dex")
            this.keystore = readAssetBytes(context, "debug.keystore")
        }
        if (!assets.isComplete()) {
            throw IllegalStateException("注入资源（验证 dex / keystore）加载失败")
        }

        val cb = object : InjectCallback {
            override fun onState(state: Int) {}
            override fun onProgress(message: String) {
                onLog(message)
            }
        }

        try {
            val out = ApkInjector.run(inputApk, cfg, assets, cb)
            val published = File(cfg.outputApk.removeSuffix(".pending"))
            check(out.renameTo(published)) { "校验已完成，但发布文件失败" }
            return published.absolutePath
        } catch (t: Throwable) {
            File(cfg.outputApk).delete()
            throw t
        }
    }

    private fun readAssetBytes(context: Context, asset: String): ByteArray {
        context.assets.open(asset).use { return it.readBytes() }
    }

    private fun resolveOutput(inputApk: String): String {
        val base = File(inputApk).nameWithoutExtension
        val dir = File(Environment.getExternalStorageDirectory(), "喵咕网络验证/对接")
        if (!dir.exists()) dir.mkdirs()
        return File(dir, "${base}_${java.util.UUID.randomUUID()}_注入版.apk").absolutePath
    }
}
