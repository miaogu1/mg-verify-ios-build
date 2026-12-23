package com.miaugu.injector.engine;

/**
 * 注入参数。由注入器界面收集后传给 {@link ApkInjector#run}。
 */
public class Config {

    /** 目标 APK 路径 */
    public String inputApk;

    /** 用户上传的自定义应用图标路径（PNG/JPG/WEBP，可空） */
    public String customIconPath = "";

    /** 输出 APK 路径（可为空，空则自动生成） */
    public String outputApk;

    /** 应用编号（后台"喵咕网络验证"应用编号） */
    public String appId = "1557";

    /** 应用密钥（SDK 签名用） */
    public String appKey = "6432815552287156";

    /** 公告变量 ID */
    public int noticeId = 1146;

    /** 购卡变量 ID */
    public int shopId = 1147;

    /** 心跳间隔(ms) */
    public int heartTime = 60000;
    public int heartErrorCount = 5;
    public String version = "1.0.0";

    /** 服务器域名 */
    public String home = "yz.blyfw.cn";

    /** 服务端 DH 公钥(hex)；非空时写入配置替换 libgconfig.so 内置公钥，可指向任意后端平台 */
    public String serverPubKey = "";

    /** 目标主 Activity；留空=自动识别 */
    public String targetActivity = "";

    /** 目标 Application 类；留空=从清单 android:name 自动识别 */
    public String targetApplication = "";

    /**
     * 是否同时把触发调用注入目标 APK 的 Application 类的 onCreate。
     * 默认关闭：Application.onCreate 在进程启动早期执行，早于 classes2.dex
     * （存放 load.tencent.lib.* 验证类）被 PathClassLoader 加入路径，导致
     * NoClassDefFoundError / ClassNotFoundException 一启动即闪退
     * （如 IAPP 加固壳的 com.iapp.app.x5.APPAplication）。主 Activity 的
     * onCreate 执行时所有 dex 均已加载，验证类必然可解析，故仅注入主 Activity。
     */
    public boolean injectApplication = false;

    /**
     * 是否把触发调用注入目标 APK 的主 Activity 的 onCreate，
     * 使 App 一启动即弹卡密验证窗。
     *
     * <p>★ 默认关闭：主动改写目标入口类（onCreate/onResume/onStart/<init>）存在
     * VerifyError 风险——改造写死 try/switch 边界、构造器 super() 前 this 未初始化等，
     * 对 AndLua/LuaActivity、iAPP 等运行库目标极易一启动即闪退。验证已证明
     * 「零改写 Provider 方案」最稳：manifest 已注入 InjectProvider，系统在进程启动时
     * 自动实例化它并触发验证，无需改动任何目标字节码。仅当个别目标 Provider 不生效
     * 时才需要手动开启本开关。</p>
     */
    public boolean injectTargetDex = false;

    /** baksmali.jar 路径；留空则用环境变量 INJ_BAKSMALI 或 /workspace 默认工具链 */
    public String baksmaliJar = null;

    /** smali.jar 路径；留空则用环境变量 INJ_SMALI 或 /workspace 默认工具链 */
    public String smaliJar = null;

    /** ContentProvider authority 后缀，完整 authority = 目标包名 + authoritySuffix */
    public String authoritySuffix = ".miaugu.inject";

    /** 目标最低系统版本（签名用 minSdk） */
    public int minSdk = 24;

    /** 是否注入验证 dex */
    public boolean injectDex = true;

    /**
     * 是否把验证 dex（load.tencent.lib.*）合并进目标主 classes.dex 而非单独塞 classes2.dex。
     * <p>对使用自定义 DexClassLoader / 加固壳（iAPP 等）的目标，单独塞 classes2.dex 可能不被
     * 加载，导致 InjectActivator 在目标 onCreate 里 {@code NoClassDefFoundError} 闪退。
     * 合并后验证类与主 Activity 同 dex 同 classloader，彻底规避。默认开启。</p>
     */
    public boolean mergeVerifyIntoMainDex = true;

    /** 是否把 appId/appKey/noticeId/shopId/heartTime/home/serverPubKey 直接 patch 进 verify dex（默认开启） */
    public boolean patchDexConfig = true;

    /** @deprecated 已废弃：配置改为直接 patch 进 verify dex，不再写入 assets/miaugu_cfg.txt 明文文件 */
    @Deprecated
    public boolean writeRuntimeConfig = false;

    /** Provider authority（由引擎基于目标包名计算） */
    public String providerAuthority = "";
}