package com.miaugu.injector.engine;

import com.miaugu.injector.engine.Axml.Attr;
import com.miaugu.injector.engine.Axml.Node;

import java.util.HashSet;
import java.util.List;
import java.util.Set;

/**
 * 清单注入器：在解析后的 {@link Axml} 上做最小安全改写，保证注入后目标 APK 可正常安装并触发验证。
 *
 * <p>核心逻辑：</p>
 * <ul>
 *   <li>{@code <manifest>} 下补齐缺失的 {@code <uses-permission>}（去重）。</li>
 *   <li>{@code <application>} 开始标签后插入
 *       {@code <provider load.tencent.lib.InjectProvider>} 与
 *       {@code <service load.tencent.lib.KeepAliveService>}（如已存在则跳过）。</li>
 *   <li>所有新增字符串追加到 StringPool 末尾（保持旧索引），新增 android 属性名补齐资源映射。</li>
 * </ul>
 *
 * <p>注入结果同时解析出目标包名与（可选的）主 Activity，供上层日志/校验使用。</p>
 */
public final class ManifestInjector {

    public static final String NS_ANDROID = "http://schemas.android.com/apk/res/android";

    private static final int ATTR_NAME = 0x01010003;
    private static final int ATTR_EXPORTED = 0x01010010;
    private static final int ATTR_PROCESS = 0x01010011;
    private static final int ATTR_AUTHORITY = 0x01010018;

    /** 待补齐的权限（按常规顺序），注入前先读取已有的做去重 */
    private static final String[] PERMISSIONS = {
            "android.permission.INTERNET",
            "android.permission.ACCESS_NETWORK_STATE",
            "android.permission.SYSTEM_ALERT_WINDOW",
            "android.permission.WAKE_LOCK",
            "android.permission.FOREGROUND_SERVICE",
            "android.permission.POST_NOTIFICATIONS"
    };

    private static final String PROVIDER_CLASS = "load.tencent.lib.InjectProvider";
    private static final String SERVICE_CLASS = "load.tencent.lib.KeepAliveService";
    /** 验证弹窗的窗口宿主 Activity（零改写目标类方案：由 Provider 拉起本 Activity 承载验证 UI） */
    private static final String ACTIVITY_CLASS = "load.tencent.lib.VerifyActivity";

    /** 解析后的目标包名 */
    public String packageName;
    /** 解析出的主 Activity（完整类名） */
    public String mainActivity;
    /** application 下全部 activity（完整类名，按清单声明顺序），供 UI 下拉选择入口 */
    public java.util.List<String> allActivities = new java.util.ArrayList<String>();
    /** 解析出的 Application 类（android:name 完整类名），可为 null */
    public String applicationClass;
    /** 目标 APK 声明的 minSdkVersion（<uses-sdk android:minSdkVersion>），-1 表示未声明 */
    public int minSdkVersion = -1;

    /**
     * iAPP 固定入口。注意：系统实际 launchable activity 是
     * {@code com.iapp.app.run.mian}（拼写 m-i-a-n，iAPP 壳真入口），
     * 而非 run.main。清单里常同时存在 mian / main / main2 / main3，
     * 只有 mian 被系统作为 LAUNCHER 启动。必须用 mian。
     */
    private static final String ENTRY_IAPP = "com.iapp.app.run.mian";
    /** iAPP 备选入口（个别版本可能以 run.main 为启动） */
    private static final String ENTRY_IAPP_MAIN = "com.iapp.app.run.main";
    /** AndLua / LuaAppX / LuaAppX Pro 共用的 Lua Activity 入口 */
    private static final String ENTRY_ANDLUA = "com.androlua.LuaActivity";

    private final Axml ax;
    private int androidNs;

    public ManifestInjector(Axml ax) {
        this.ax = ax;
        this.androidNs = ax.intern(NS_ANDROID);
    }

    /**
     * 执行注入，返回新的 AXML 字节。
     */
    public byte[] injectAndWrite(Config cfg) {
        this.cfg = cfg;
        // 1. 找到 manifest / application 开始节点
        int manifestIdx = -1;
        int applicationIdx = -1;
        for (int i = 0; i < ax.nodes.size(); i++) {
            Node n = ax.nodes.get(i);
            if (n.type != Axml.NODE_START_TAG) {
                continue;
            }
            String name = ax.str(n.name);
            if ("manifest".equals(name) && manifestIdx < 0) {
                manifestIdx = i;
                packageName = readPackageName(n);
            } else if ("application".equals(name) && applicationIdx < 0) {
                applicationIdx = i;
                applicationClass = readApplicationClass(n);
            } else if ("uses-sdk".equals(name)) {
                minSdkVersion = readMinSdkVersion(n);
            }
        }
        if (manifestIdx < 0 || applicationIdx < 0) {
            throw new IllegalStateException("AndroidManifest 中缺少 <manifest> 或 <application> 节点");
        }

        // 2. 收集已有权限 / 已有 provider / service
        Set<String> havePerms = new HashSet<String>();
        boolean haveProvider = false;
        boolean haveService = false;
        boolean haveActivity = false;
        for (Node n : ax.nodes) {
            if (n.type != Axml.NODE_START_TAG) {
                continue;
            }
            String tag = ax.str(n.name);
            if ("uses-permission".equals(tag)) {
                int v = ax.getAndroidAttrString(n, "name");
                if (v >= 0) {
                    havePerms.add(ax.strings.get(v));
                }
            } else if ("provider".equals(tag)) {
                int v = ax.getAndroidAttrString(n, "name");
                if (v >= 0 && PROVIDER_CLASS.equals(ax.strings.get(v))) {
                    haveProvider = true;
                }
            } else if ("service".equals(tag)) {
                int v = ax.getAndroidAttrString(n, "name");
                if (v >= 0 && SERVICE_CLASS.equals(ax.strings.get(v))) {
                    haveService = true;
                }
            } else if ("activity".equals(tag)) {
                int v = ax.getAndroidAttrString(n, "name");
                if (v >= 0 && ACTIVITY_CLASS.equals(ax.strings.get(v))) {
                    haveActivity = true;
                }
            }
        }

        // 3. 自动识别主 Activity（若配置未指定）
        if (cfg.targetActivity == null || cfg.targetActivity.trim().isEmpty()) {
            mainActivity = resolveMainActivity(applicationIdx);
        } else {
            mainActivity = normalizeClass(cfg.targetActivity.trim(), packageName);
        }

        // 4. 在 <manifest> 后注入缺失的 uses-permission
        List<Node> permNodes = new java.util.ArrayList<Node>();
        for (String p : PERMISSIONS) {
            if (havePerms.contains(p)) {
                continue;
            }
            permNodes.add(buildUsesPermission(p));
        }
        if (!permNodes.isEmpty()) {
            int at = manifestIdx + 1;
            // ★ 修复：每个权限必须是「平铺的自闭合元素 START 紧跟其 END」，
            //   不能把全部 START 先挤在一起（那会被解析成嵌套）。
            //   用一个递增的下标逐个插入 [START, END]，保证它们是兄弟节点。
            for (Node p : permNodes) {
                ax.nodes.add(at++, p);
                ax.nodes.add(at++, AxmlWriter.endTag(p));
            }
        }

        // 5. 在 <application> 开始标签后插入 <provider> 与 <service>（如已存在则跳过）。
        //    ★ Provider 触发方案：作为独立新 classesN.dex 提供的验证类（含 InjectProvider）
        //    由系统在进程启动时自动加载并实例化，Provider.onCreate() 触发验证弹窗。
        //    该方案「零改写目标 dex」——不往任何目标类字节码里插桩，从根上避免
        //    baksmali/smali 整包重组把 GoApplication 之类目标类写坏（Direct/virtual 错、
        //    try 块断在指令中间、未初始化 this 当 Context 传等 VerifyError）的可能。
        //    系统 PathClassLoader 从 base.apk 自动装载全部 classes*.dex（API 21+），
        //    Provider 在 handleBindApplication 阶段实例化时验证 dex 已就位于 classpath。
        //    注意此时 application 的下标可能因上面插入 permissions 而改变，需重新定位
        applicationIdx = findStartTagIndex("application", manifestIdx);
        if (applicationIdx < 0) {
            throw new IllegalStateException("重新定位 <application> 失败");
        }
        List<Node> add = new java.util.ArrayList<Node>();
        if (!haveActivity) {
            add.add(buildActivity());
        }
        if (!haveService) {
            add.add(buildService());
        }
        if (!haveProvider) {
            add.add(buildProvider(packageName));
        }
        if (!add.isEmpty()) {
            // 以 application 开始节点相对整个列表的位置，逐个在其后插入
            int idx = applicationIdx;
            for (Node toAdd : add) {
                ax.nodes.add(idx + 1, AxmlWriter.endTag(toAdd));
                ax.nodes.add(idx + 1, toAdd);
                idx += 2;
            }
        }

        return AxmlWriter.write(ax);
    }

    private int findStartTagIndex(String name, int from) {
        for (int i = from; i < ax.nodes.size(); i++) {
            Node n = ax.nodes.get(i);
            if (n.type == Axml.NODE_START_TAG && name.equals(ax.str(n.name))) {
                return i;
            }
        }
        return -1;
    }

    /** 读取无命名空间的 package 属性 */
    private String readPackageName(Node manifest) {
        for (Attr a : manifest.attrs) {
            if ((a.ns & 0xFFFFFFFFL) == 0xFFFFFFFFL && "package".equals(ax.str(a.name))) {
                if (a.isString()) {
                    return ax.str((int) a.valueData);
                }
                if (a.rawValue >= 0) {
                    return ax.str(a.rawValue);
                }
            }
        }
        return null;
    }

    /** 读取 <application> 的 android:name 属性（归一化为完整类名） */
    private String readApplicationClass(Node application) {
        int v = ax.getAndroidAttrString(application, "name");
        if (v < 0) {
            return null;
        }
        return normalizeClass(ax.str(v), packageName);
    }

    /** 读取 <uses-sdk> 的 android:minSdkVersion（int 属性，资源ID 0x0101020c），找不到返回 -1 */
    private int readMinSdkVersion(Node usesSdk) {
        for (Attr a : usesSdk.attrs) {
            if (a.ns == androidNs && "minSdkVersion".equals(ax.str(a.name))) {
                // int 属性：valueData 即数值；字符串属性则尝试解析
                if (!a.isString()) {
                    return (int) a.valueData;
                }
                String s = ax.str((int) a.valueData);
                if (s != null) {
                    try {
                        return Integer.parseInt(s.trim());
                    } catch (NumberFormatException ignored) {
                    }
                }
            }
        }
        return -1;
    }

    /** 遍历 application 子树，收集全部 activity + launcher，再按优先级选取注入入口 */
    /**
     * 扫描 application 下全部 activity，填充 {@link #allActivities}（按清单声明顺序），
     * 并按优先级返回推荐入口。
     * @param applicationIdx application 开始节点下标
     */
    public String resolveMainActivity(int applicationIdx) {
        List<String> list = new java.util.ArrayList<String>();
        allActivities = new java.util.ArrayList<String>();
        String launcher = null;
        int depth = 0; // 相对 application 的嵌套深度
        for (int i = applicationIdx; i < ax.nodes.size(); i++) {
            Node n = ax.nodes.get(i);
            if (n.type == Axml.NODE_START_TAG) {
                if (depth == 1 && ax.isTag(n, "activity")) {
                    String act = normalizeClass(activityName(n), packageName);
                    if (act != null) {
                        list.add(act);
                        allActivities.add(act);
                    }
                    String l = scanActivityForLauncher(i);
                    if (l != null) {
                        launcher = l;
                    }
                }
                depth++;
            } else if (n.type == Axml.NODE_END_TAG) {
                depth--;
                if (depth <= 0) {
                    break; // 已离开 application
                }
            }
        }
        return pickEntry(list, launcher);
    }

    /** UI 下拉选择用的清单扫描结果 */
    public static final class ResolvedInfo {
        public String packageName;
        public String recommended; // 推荐入口（完整类名，可为 null）
        public java.util.List<String> activities; // 全部 activity，按清单声明顺序

        ResolvedInfo(String pkg, String rec, java.util.List<String> acts) {
            this.packageName = pkg;
            this.recommended = rec;
            this.activities = acts;
        }
    }

    /**
     * 仅解析清单（不注入），返回包名、推荐入口与全部 activity 列表，
     * 供主界面在选中 APK 后弹出下拉让用户选择目标主 Activity。
     */
    public static ResolvedInfo inspect(byte[] manifestXml) {
        Axml ax = Axml.parse(manifestXml, 0, manifestXml.length);
        ManifestInjector mi = new ManifestInjector(ax);
        int applicationIdx = -1;
        for (int i = 0; i < ax.nodes.size(); i++) {
            Node n = ax.nodes.get(i);
            if (n.type != Axml.NODE_START_TAG) {
                continue;
            }
            String name = ax.str(n.name);
            if ("manifest".equals(name) && mi.packageName == null) {
                mi.packageName = mi.readPackageName(n);
            } else if ("application".equals(name) && applicationIdx < 0) {
                applicationIdx = i;
                mi.applicationClass = mi.readApplicationClass(n);
            }
        }
        if (mi.packageName == null || applicationIdx < 0) {
            return new ResolvedInfo(mi.packageName, null, new java.util.ArrayList<String>());
        }
        String rec = mi.resolveMainActivity(applicationIdx);
        return new ResolvedInfo(mi.packageName, rec, mi.allActivities);
    }

    /**
     * 按优先级选取注入入口（推荐项）。
     *
     * <p>为什么"真实入口"优先于系统声明的 LAUNCHER：很多壳/调试/演示包把启动 Activity
     * 设成 {@code DisplayActivity / SplashActivity / DebugActivity} 之类，Android 确实会先启动它，
     * 但用户要注入的往往是真正的业务主界面（多为 *MainActivity）。因此这里：
     * 封装壳（iAPP/AndLua）仍优先进驻（否则壳不加载验证类），随后优先"入口名关键词"，
     * 最后才落到系统 MAIN+LAUNCHER。选中后仍可在 UI 下拉里换成任意 Activity 覆盖推荐。</p>
     *
     * 优先级：
     * 1) iAPP 真入口 com.iapp.app.run.mian（系统 LAUNCHER，用户指定）；
     * 2) iAPP 备选 com.iapp.app.run.main；
     * 3) AndLua / LuaAppX 共用 Lua Activity；
     * 4) 真实业务入口关键词：全限定名以 MainActivity / LaunchActivity / Application 结尾（按序）；
     * 5) 系统声明 LAUNCHER（带 MAIN+LAUNCHER）；
     * 6) 兜底：列表第一个。
     */
    private String pickEntry(List<String> list, String launcher) {
        if (list == null || list.isEmpty()) {
            return null;
        }
        // 1. ★ iAPP 真入口 mian（系统 LAUNCHER，用户指定）
        if (list.contains(ENTRY_IAPP)) {
            return ENTRY_IAPP;
        }
        // 2. iAPP 备选入口 run.main（兼容个别版本）
        if (list.contains(ENTRY_IAPP_MAIN)) {
            return ENTRY_IAPP_MAIN;
        }
        // 3. AndLua / LuaAppX 共用 Lua Activity
        if (list.contains(ENTRY_ANDLUA)) {
            return ENTRY_ANDLUA;
        }
        // 4. 真实业务入口关键词：MainActivity > LaunchActivity > Application（按序首命中）
        String[] entryKeywords = {"MainActivity", "LaunchActivity", "Application"};
        for (String kw : entryKeywords) {
            for (String activity : list) {
                if (activity != null && activity.endsWith(kw)) {
                    return activity;
                }
            }
        }
        // 5. 系统声明 LAUNCHER（带 MAIN+LAUNCHER）
        if (launcher != null && !launcher.isEmpty() && list.contains(launcher)) {
            return launcher;
        }
        // 6. 兜底：列表第一个
        return list.get(0) == null ? "" : list.get(0);
    }

    private String activityName(Node activity) {
        int v = ax.getAndroidAttrString(activity, "name");
        if (v < 0) {
            return null;
        }
        return ax.str(v);
    }

    /**
     * 从 activity 开始下标出发，扫描其子树；若同时出现 android.intent.action.MAIN
     * 与 android.intent.category.LAUNCHER，则返回该 activity 的完整类名，否则 null。
     */
    private String scanActivityForLauncher(int activityStartIdx) {
        boolean main = false;
        boolean launcher = false;
        int depth = 0;
        for (int i = activityStartIdx; i < ax.nodes.size(); i++) {
            Node n = ax.nodes.get(i);
            if (n.type == Axml.NODE_START_TAG) {
                if (depth >= 1) {
                    int v = ax.getAndroidAttrString(n, "name");
                    String val = v >= 0 ? ax.str(v) : null;
                    if (ax.isTag(n, "action") && "android.intent.action.MAIN".equals(val)) {
                        main = true;
                    } else if (ax.isTag(n, "category")
                            && "android.intent.category.LAUNCHER".equals(val)) {
                        launcher = true;
                    }
                }
                depth++;
            } else if (n.type == Axml.NODE_END_TAG) {
                depth--;
                if (depth <= 0) {
                    break; // activity 结束
                }
            }
        }
        if (main && launcher) {
            return normalizeClass(activityName(ax.nodes.get(activityStartIdx)), packageName);
        }
        return null;
    }

    /* ---------------- 注入节点构造 ---------------- */

    private Node buildUsesPermission(String permission) {
        Node tag = AxmlWriter.startTag("uses-permission");
        tag.name = ax.intern("uses-permission");
        tag.lineNumber = 1;
        tag.attrs = new java.util.ArrayList<Attr>(1);
        tag.attrs.add(stringAttr("name", permission));
        return tag;
    }

    private Node buildActivity() {
        Node tag = AxmlWriter.startTag("activity");
        tag.name = ax.intern("activity");
        tag.lineNumber = 1;
        tag.attrs = new java.util.ArrayList<Attr>(2);
        tag.attrs.add(stringAttr("name", ACTIVITY_CLASS));
        tag.attrs.add(boolAttr("exported", false));
        return tag;
    }

    private Node buildProvider(String pkg) {
        Node tag = AxmlWriter.startTag("provider");
        tag.name = ax.intern("provider");
        tag.lineNumber = 1;
        tag.attrs = new java.util.ArrayList<Attr>(3);
        tag.attrs.add(stringAttr("name", PROVIDER_CLASS));
        tag.attrs.add(stringAttr("authority", pkg + authoritySuffix()));
        tag.attrs.add(boolAttr("exported", false));
        return tag;
    }

    private Node buildService() {
        Node tag = AxmlWriter.startTag("service");
        tag.name = ax.intern("service");
        tag.lineNumber = 1;
        tag.attrs = new java.util.ArrayList<Attr>(2);
        tag.attrs.add(stringAttr("name", SERVICE_CLASS));
        tag.attrs.add(boolAttr("exported", false));
        return tag;
    }

    private Config cfg;

    private String authoritySuffix() {
        return cfg == null ? ".miaugu.inject" : cfg.authoritySuffix;
    }

    private Attr stringAttr(String attrName, String value) {
        int nameIdx = ax.intern(attrName);
        // 补齐 android attr 资源映射
        putAttrResId(attrName, nameIdx);
        int androidIdx = ax.intern(NS_ANDROID);
        Attr a = new Attr();
        a.ns = androidIdx;
        a.name = nameIdx;
        a.rawValue = ax.intern(value);
        a.valueType = 0x03;      // TYPE_STRING
        a.valueData = a.rawValue;
        return a;
    }

    private Attr boolAttr(String attrName, boolean value) {
        int nameIdx = ax.intern(attrName);
        putAttrResId(attrName, nameIdx);
        Attr a = new Attr();
        a.ns = ax.intern(NS_ANDROID);
        a.name = nameIdx;
        a.rawValue = -1;
        a.valueType = 0x12;      // TYPE_INT_BOOLEAN
        a.valueData = value ? 1 : 0;
        return a;
    }

    /** 若属性名属于 android 命名空间属性，则写入资源映射 */
    private void putAttrResId(String attrName, int stringIdx) {
        int id = resourceIdOfAttr(attrName);
        if (id != 0) {
            Integer old = ax.resourceMap.get(stringIdx);
            if (old == null || old.intValue() == 0) {
                ax.resourceMap.put(stringIdx, id);
            }
        }
    }

    private int resourceIdOfAttr(String attrName) {
        if ("name".equals(attrName)) return ATTR_NAME;
        if ("exported".equals(attrName)) return ATTR_EXPORTED;
        if ("process".equals(attrName)) return ATTR_PROCESS;
        if ("authority".equals(attrName)) return ATTR_AUTHORITY;
        return 0;
    }

    private String normalizeClass(String cls, String pkg) {
        if (cls == null) {
            return null;
        }
        cls = cls.trim();
        if (cls.startsWith(".")) {
            return pkg + cls;
        }
        if (cls.indexOf('.') < 0) {
            return pkg + "." + cls;
        }
        return cls;
    }

    @Override
    public String toString() {
        return "ManifestInjector{package=" + packageName + ", mainActivity=" + mainActivity + "}";
    }
}