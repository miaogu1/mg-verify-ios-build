package com.miaugu.injector.engine;

import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.TreeMap;
import java.util.zip.CRC32;
import java.util.zip.ZipEntry;
import java.util.zip.ZipInputStream;
import java.util.zip.ZipOutputStream;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;

/**
 * APK 注入引擎（纯 Java，不依赖 apktool）。
 *
 * <p>流程：</p>
 * <ol>
 *   <li>解包：ZipInputStream 读取目标 APK，跳过签名文件（META-INF/*.SF、*.RSA、*.DSA、MANIFEST.MF）。</li>
 *   <li>AXML 改写：解析并重写 AndroidManifest.xml（权限 + provider/service），见 {@link ManifestInjector}。</li>
 *   <li>塞资源：verify_classes2.dex 作为新的 classesN.dex；4 个 .so 写入 lib/&lt;abi&gt;/</li>
 *   <li>重打包：ZipOutputStream 输出未签名 APK（resources.arsc DEFLATED，.so STORED）。</li>
 *   <li>发布：内嵌 apksig（v1+v2+v3）用 debug.keystore 签名。</li>
 * </ol>
 */
public final class ApkInjector {

    private ApkInjector() {
    }

    private static final String MANIFEST_NAME = "AndroidManifest.xml";

    /** 注入后自检的标记：验证类描述符（注入调用会引用它，宿主 dex 里有它就是真注入了） */
    private static final String INJECT_MARKER = "Lload/tencent/lib/InjectActivator;";

    /**
     * zip 条目固定时间戳(ms，2010-01-01 00:00:00 UTC)。
     * 保证注入产物逐字节可复现：重打包默认取当前系统时钟作为条目时间，两次注入整体字节
     * 必然不同（尽管内容一致），无法满足"完整一模一样"。设固定值后同配置同源产物可复现。
     */
    private static final long ZIP_FIXED_TIME = 1262304000000L;

    /** 合并前置方法数上限守卫：宿主方法数超过该值即跳过合并（合并必远超 65535 上限），减少整包白跑 */
    private static final long MERGE_METHOD_GUARD = 55000L;
    /** 整包 baksmali/smali 重组认为安全的宿主方法数上限；超过则宁可中止也不整包重组（防 method_ids 打乱闪退） */
    private static final long METHOD_SAFE_LIMIT = 55000L;

    /** 解包流式落盘阈值：非 dex/清单条目超过 2MB 写临时文件，不驻留内存（支撑不限大小的 APK 注入） */
    private static final long SPILL_THRESHOLD = 2L * 1024 * 1024;

    /** 待跳过的签名文件（小写比较） */
    private static boolean isSignatureFile(String name) {
        if (name == null) {
            return false;
        }
        String n = name.toLowerCase(Locale.ROOT);
        if (n.startsWith("meta-inf/")) {
            String base = n.substring("meta-inf/".length());
            if (base.endsWith(".sf") || base.endsWith(".rsa") || base.endsWith(".dsa")
                    || "manifest.mf".equals(base)) {
                return true;
            }
        }
        return false;
    }

    /**
     * 执行注入。
     *
     * @return 输出 APK 的 File
     */
    public static File run(String inputApk, Config cfg, InjectionAssets assets,
                           InjectCallback cb) {
        cb = cb == null ? new NoopCallback() : cb;
        File in = new File(inputApk);
        if (!in.exists()) {
            cb.onState(InjectCallback.STATE_ERROR);
            throw new IllegalArgumentException("目标 APK 不存在: " + inputApk);
        }
        if (assets == null || !assets.isComplete()) {
            cb.onState(InjectCallback.STATE_ERROR);
            throw new IllegalArgumentException("注入资源（dex/so/keystore）未加载完整");
        }
        File out = resolveOutput(in, cfg);
        if (out.exists()) {
            //noinspection ResultOfMethodCallIgnored
            out.delete();
        }

        // ★ 大小不限：解包改为流式落盘（大条目不驻留内存），整包体积不再受
        //   largeHeap 约束；只需保证临时目录磁盘空间足够容纳解压内容。
        //   临时目录放在输出目录（保证可写）而非输入 APK 所在目录：用户直接选的
        //   APK 可能位于 OTG/SAF 只读目录，若建在输入目录会创建失败。
        File tmpBase = out.getParentFile() != null ? out.getParentFile() : in.getParentFile();
        final File tmpDir = new File(tmpBase, "mginject_tmp_"
                + Long.toHexString(System.currentTimeMillis()));
        try {
            long uSize = unpackedSize(in);
            long free = tmpDir.getFreeSpace();
            if (free > 0 && uSize + (256L * 1024 * 1024) > free) {
                cb.onState(InjectCallback.STATE_ERROR);
                throw new IllegalArgumentException("目标 APK 解压后约 " + (uSize / 1024 / 1024)
                        + "MB，设备剩余空间不足（可用 " + (free / 1024 / 1024)
                        + "MB）。请清理存储空间后重试。");
            }
        } catch (IOException ioe) {
            // 统计失败不阻断主流程（后续 unpack 会再报真实错误）
        }

        cb.onState(InjectCallback.STATE_START);
        cb.onProgress("开始注入 -> " + in.getName());

        try {
            // ---------- 1. 解包（大文件流式落盘到临时目录） ----------
            cb.onState(InjectCallback.STATE_UNPACK);
            if (!tmpDir.exists() && !tmpDir.mkdirs()) {
                throw new IllegalStateException("无法创建注入临时目录: " + tmpDir);
            }
            List<Entry> entries = unpack(in, tmpDir, cb);
            cb.onProgress("解包完成，共 " + entries.size() + " 个条目");

            // ---------- 1.5 自定义应用图标 ----------
            applyCustomIcon(entries, cfg, cb);

            // ---------- 2. AXML 改写 ----------
            cb.onState(InjectCallback.STATE_MANIFEST);
            byte[] manifest = takeEntry(entries, MANIFEST_NAME);
            if (manifest == null) {
                throw new IllegalStateException("目标 APK 缺少 AndroidManifest.xml");
            }
            Axml ax = Axml.parse(manifest, 0, manifest.length);
            ManifestInjector injector = new ManifestInjector(ax);
            byte[] newManifest = injector.injectAndWrite(cfg);
            cfg.providerAuthority = (injector.packageName == null ? "" : injector.packageName)
                    + cfg.authoritySuffix;
            putEntry(entries, MANIFEST_NAME, newManifest);
            cb.onProgress("清单改写完成：package=" + injector.packageName
                    + " 主Activity=" + injector.mainActivity
                    + " Application=" + injector.applicationClass
                    + " provider=" + cfg.providerAuthority);

            // ---------- 2.5 目标 Dex 触发注入 ----------
            // 在承载入口的 dex（可能不是 classes.dex）的主 Activity 与（可选）Application 的 onCreate 插入验证调用，
            // App 一启动即弹验证窗。activate() 幂等，多入口只会真实弹一次。
            boolean mergedVerify = false; // 验证 dex 是否已并入承载入口的 dex（避免第3步重复塞独立验证dex）
            if (cfg.injectTargetDex) {
                String main = (cfg.targetActivity != null && cfg.targetActivity.trim().length() > 0)
                            ? cfg.targetActivity.trim()
                            : injector.mainActivity;
                if (main != null && main.length() > 0) {
                    String bakJar = resolveSmaliJar(cfg.baksmaliJar, "INJ_BAKSMALI", "baksmali");
                    String smaJar = resolveSmaliJar(cfg.smaliJar, "INJ_SMALI", "smali");

                    // ★ 多 dex 定位：入口类可能在 classes2/3.dex（大 App 常如此）或压根不在可见 dex
                    //   （加固壳把真实类加密，运行时才解密加载）。先收集所有 classes*.dex。
                    List<Entry> sourceDexes = collectSourceDexes(entries);

                    // 候选入口按优先级找：主 Activity 优先；若它不在任何可见 dex（加固壳），
                    // 降级到还留在可见 dex 里的 Application 作为触发入口。
                    String appCls = (cfg.targetApplication != null
                            && cfg.targetApplication.trim().length() > 0)
                            ? cfg.targetApplication.trim()
                            : injector.applicationClass;
                    List<Entry> hosting = new ArrayList<Entry>(2); // 与 targets 一一对应的宿主
                    List<String> targets = new ArrayList<String>(2);
                    boolean entryIsApplication = false;

                    Entry mainHost = findDexContainer(sourceDexes, "L" + main.replace('.', '/') + ";");
                    if (mainHost != null) {
                        hosting.add(mainHost);
                        targets.add(main);
                    }
                    if (appCls != null && appCls.length() > 0
                            && !targets.contains(appCls)) {
                        Entry appHost = findDexContainer(sourceDexes, "L" + appCls.replace('.', '/') + ";");
                        if (appHost != null) {
                            // 主 Activity 与 Application 同 dex 时一并作为入口注入；
                            // 主 Activity 不在任何 dex 时，Application 独立作为触发入口。
                            if (mainHost != null && appHost != mainHost) {
                                hosting.add(appHost);
                                targets.add(appCls);
                                entryIsApplication = false; // 两者都在，主 Activity 仍是首选
                            } else if (mainHost == null) {
                                hosting.add(appHost);
                                targets.add(appCls);
                                entryIsApplication = true; // 加固壳：主 Activity 缺失，降级 Application
                            } else {
                                // 同 dex，已在上面一并处理（targets 已含 main；补齐 app）
                                hosting.set(0, mainHost);
                                targets.add(appCls);
                            }
                        }
                    }

                    if (hosting.isEmpty() || targets.isEmpty()) {
                        // 主 Activity 与 Application 在所有可见 dex 都不存在（整包加固、可见 dex 只有壳），
                        // 无法补充任何真实触发入口，产物必定不带验证调用——明确中止，不再产出废包。
                        if (appCls != null && appCls.length() > 0) {
                            throw new IllegalStateException("注入中止：入口类 " + main + " 与 Application "
                                    + appCls + " 在所有 classes*.dex 中均未找到。该目标被加固，真实类运行时才解密，"
                                    + "当前无法注入验证触发，已停止产出不带验证调用的废包。请在界面指定目标主Activity项，"
                                    + "或换一个未被整包加固的目标。");
                        }
                        throw new IllegalStateException("注入中止：入口类 " + main + " 在所有 classes*.dex 中均未找到。"
                                + "该目标被加固，真实类运行时才解密，当前无法注入验证触发，已停止产出废包。"
                                + "请在界面指定目标主Activity项，或换一个未被整包加固的目标。");
                    }

                    // 只取优先级最高的宿主注入（多宿主跨 dex 时选首个，避免改动分散）
                    Entry host = hosting.get(0);
                    if (targets.size() > 1 && hosting.size() > 1) {
                        // 主 Activity 与 Application 分属不同 dex：仅保留优先级最高的那个入口注入，
                        // 避免跨 dex 触发不确定性，保证行为单一可预期。
                        targets = new ArrayList<String>(1);
                        targets.add(targets.get(0));
                        hosting = hosting.subList(0, 1);
                    }

                    // ★ 清除残留旧注入配置：若输入包本身就是注入过的（例如拿上一次的
                    //   注入结果再次注入另一个应用），其旧独立验证 dex 里带着上一位应用的
                    //   公钥/密钥，必须剔除——因为本轮必定会重新塞入含当前应用配置的
                    //   全新验证类（并入宿主 或 新增独立 dex），旧的那份只会让公钥残留。
                    int droppedStale = dropStaleInjectedDex(entries, host);
                    if (droppedStale > 0) {
                        cb.onProgress("已移除 " + droppedStale
                                + " 份残留旧注入 dex（避免公钥残留上次应用配置）");
                    }

                    if (entryIsApplication) {
                        cb.onProgress("主Activity类(" + main + ")不在任何可见dex，降级注入 Application "
                                + targets.get(0) + " 的 onCreate（Application.onCreate 触发早，验证类将并入同 dex 以避免早加载闪退）");
                    }
                    cb.onProgress("目标 Dex 触发注入 -> " + join(targets)
                             + (host.name.equals("classes.dex") ? "" : "（入口在多dex，宿主=" + host.name + "）"));
                        byte[] patched;
                        boolean mergeWanted = cfg.injectDex && cfg.mergeVerifyIntoMainDex;
                        // Application 作为入口时强制合并：Application.onCreate 触发早于次级 dex 加载，
                        // 独立验证 dex 此时可能不可用，会闪 NoClassDefFoundError；并入同 dex 彻底规避。
                        if (entryIsApplication && cfg.injectDex) {
                            mergeWanted = true;
                        }
                        long hostMethods = dexMethodCount(host.data);
                        // 前置方法数预判：宿主已接近上限时合并必失败或非法，直接跳过白跑一趟。
                        if (mergeWanted && hostMethods >= MERGE_METHOD_GUARD) {
                            cb.onProgress("宿主方法数=" + hostMethods
                                    + " 已近65535上限，跳过合并，改走独立 dex 方案");
                        }
                        if (mergeWanted && hostMethods < MERGE_METHOD_GUARD) {
                            // ★ 合并方案：把验证 dex 并入「承载入口类的那个 dex」（同 dex 同 classloader），
                            //   杜绝多 dex/加固壳下验证类不被加载导致的 NoClassDefFoundError 闪退。
                            cb.onProgress("目标 Dex 触发注入(合并验证类进 " + host.name + ") -> " + join(targets)
                                    + (host.name.equals("classes.dex") ? "" : "（入口在多dex，宿主=" + host.name + "）"));
                            byte[] verifyForMerge = buildVerifyDex(assets, cfg, bakJar, smaJar);
                            // 优先走 dexlib2 进程内原生合并（天然绕开 smali 对 hutool 等
                            // 某些方法 code_item 的写入 bug，避免整包合并失败被迫回退独立 dex）。
                            try {
                                patched = dexlib2Merge(host.data, verifyForMerge, targets);
                                if (patched != null) {
                                    cb.onProgress("合并成功(进程内 dexlib2 原生合并，验证类与入口同 dex)。"
                                            + "宿主=" + host.name);
                                    mergedVerify = true;
                                }
                            } catch (Throwable t) {
                                cb.onProgress("dexlib2 原生合并未落实(" + briefErr(t) + ")，转 baksmali 合并");
                                patched = null;
                            }
                            if (patched == null) {
                                try {
                                    patched = DexTriggerInjector.injectWithExtraDex(
                                            host.data, verifyForMerge, targets, bakJar, smaJar,
                                            DexlibRunner.asTriggerRunner(), null);
                                    // ★ 方法数回退：合并后 dex 若超出 65535 方法上限，smali 重组会失败或
                                    //   生成非法 dex。直接读 dex 头 method_ids_size 判断，超限自动回退独立方案。
                                    long methodCnt = dexMethodCount(patched);
                                    if (methodCnt > 65000L) {
                                        cb.onProgress("合并后方法数=" + methodCnt
                                                + " 超出65535上限，自动回退为独立 dex 方案");
                                        patched = null;
                                    } else {
                                        mergedVerify = true;
                                    }
                                } catch (Throwable t) {
                                    // 合并过程异常（如方法数超限导致 smali 报错），同样回退独立 dex
                                    cb.onProgress("合并失败(" + (t.getMessage() == null
                                            ? t.getClass().getSimpleName() : t.getMessage())
                                            + ")，自动回退为独立 dex 方案");
                                    patched = null;
                                }
                            }
                            if (patched == null) {
                                // 回退：仅做触发注入（不合并），验证类随后作为独立 classesN.dex 塞入
                                cb.onProgress("目标 Dex 触发注入(独立 dex，不合并) -> " + join(targets));
                                patched = injectTrigger(host.data, targets, bakJar, smaJar);
                            }
                        } else {
                            // ★ 独立 dex 快速通道：先试进程内 dexlib2 无缝改写（Dexlib2Injector），
                            //   直接在内存里改 onCreate，省掉整包 baksmali/smali 文本往返。
                            //   失败回退整包 baksmali/smali 方案——但仅限方法数安全的中小 dex。
                            //   宿主方法数已逼近上限时整包重组会重排 method_ids 导致 ART 拒载闪退，
                            //   此时若快通道仍失败，宁可中止也绝不产出必崩废包。
                            long methodCntNow = dexMethodCount(host.data);
                            patched = fastInjectDexlib2(host.data, targets);
                            if (patched != null) {
                                cb.onProgress("目标 Dex 触发注入(进程内 dexlib2 快通道) -> " + join(targets));
                            } else if (methodCntNow > METHOD_SAFE_LIMIT) {
                                throw new IllegalStateException("注入中止：宿主 " + host.name + " 方法数=" +
                                        methodCntNow + " 已接近上限，且 dexlib2 快速注入失败。"
                                        + "为防整包重组破坏方法表导致启动闪退，已停止产出废包。"
                                        + "请确认注入的入口类含可注入的 onCreate/onResume/onStart/构造器，或换一个目标。");
                            } else {
                                cb.onProgress("目标 Dex 触发注入(整包 baksmali/smali 回退，方法数="
                                        + methodCntNow + " 安全) -> " + join(targets));
                                patched = DexTriggerInjector.inject(
                                        host.data, targets, bakJar, smaJar,
                                        DexlibRunner.asTriggerRunner(), null);
                            }
                        }
                        // ★ 大 dex 内存优化：注入完成后立即释放 host.data 引用，让 ART 有机会回收这块大字节数组
                        host.data = null;
                        System.gc();
                        // ★ 注入后自检：当场数宿主 dex 字节里的验证类引用，让"注入到底有没有进包"
                        //   在日志里一眼可见，不再靠事后解包搜索（那是假阴性高发区）。
                        int injectRefs = countIn(patched, INJECT_MARKER);
                        cb.onProgress("注入自检：宿主 " + host.name + " 含 "
                                + INJECT_MARKER + " 引用=" + injectRefs + " 处"
                                + (injectRefs > 0
                                        ? "（已入包：验证调用确实写进去了）"
                                        : "（警告：未发现该引用，产物将不带验证调用，需查注入路径）"));
                        // ★★ dex 结构硬校验：写包前当场校验 direct/virtual 分组，任何违规直接中止，
                        //    绝不让"方法表被写坏"的 dex 进入产物（否则装上都闪 ART 拒载的错）。
                        String structErr = dexVerifyMethodGrouping(patched);
                        if (structErr != null) {
                            throw new IllegalStateException("注入中止：宿主 " + host.name
                                    + " 方法表自检失败(" + structErr + ")。"
                                    + "已停止产出必闪退的废包，请反馈此错误信息。");
                        }
                        putEntry(entries, host.name, patched);
                        // patched 在 putEntry 后也置空，降低下一步塞资源时的峰值内存
                        patched = null;
                        cb.onProgress("目标 Dex 触发注入完成 -> " + host.name + "（" + join(targets) + "）"
                                + (mergedVerify ? "（验证类已并入宿主dex）" : ""));
                    }
                else {
                    cb.onProgress("目标 Dex 触发注入跳过：未解析到主 Activity");
                }
            }

            // ---------- 2.6 纯 Provider 方案（零目标改写）----------
            // 不往任何目标类字节码里插桩(已由 manifest provider/service/VerifyActivity 接管触发)，
            // 仅把验证 dex 追加合并进主 classes.dex，使 Provider/VerifyActivity/验证类与入口同 dex
            // 同 classloader、进程早期必可解析。这从根上避免插桩引发的 VerifyError：
            //   - 构造器里 super() 前插调用 -> Uninitialized This
            //   - onCreate 重写后 try 块 start/end 落点不对齐指令边界
            //   - 重写后 switch/array 表未 4 字节对齐
            if (!cfg.injectTargetDex && cfg.injectDex && cfg.mergeVerifyIntoMainDex) {
                cb.onProgress("Provider方案：不插桩任何目标类，验证 dex 附带合并进主 dex");
                Entry host = firstEntryNamed(entries, "classes.dex");
                if (host != null) {
                    String bakJar = resolveSmaliJar(cfg.baksmaliJar, "INJ_BAKSMALI", "baksmali");
                    String smaJar = resolveSmaliJar(cfg.smaliJar, "INJ_SMALI", "smali");
                    byte[] verifyForMerge = buildVerifyDex(assets, cfg, bakJar, smaJar);
                    long hostMethods = dexMethodCount(host.data);
                    if (hostMethods < METHOD_SAFE_LIMIT) {
                        byte[] merged = dexlib2MergeOnly(host.data, verifyForMerge);
                        if (merged != null) {
                            String structErr = dexVerifyMethodGrouping(merged);
                            if (structErr != null) {
                                throw new IllegalStateException("注入中止：Provider方案合并后"
                                        + "主 dex 方法表自检失败(" + structErr + ")");
                            }
                            putEntry(entries, "classes.dex", merged);
                            mergedVerify = true;
                            cb.onProgress("验证 dex 已并入 classes.dex（零改写目标类，Provider方案）");
                        } else {
                            // ★ 直接合并失败：方法数可能接近上限，改走"主 dex 优先重划分"兜底，
                            //   把验证类并入主 classes.dex、冷类别迁到新 secondary，保证 Application
                            //   与验证类同 dex 同 classloader，杜绝独立 dex 的跨 dex 启动闪退。
                            boolean reparted = tryRepartitionFallback(entries, host.data,
                                    verifyForMerge, injector, cfg, cb);
                            if (reparted) {
                                mergedVerify = true;
                            } else {
                                cb.onProgress("Provider方案合并失败(且重划分未成功)，验证 dex 改走独立 classesN.dex 塞入");
                            }
                        }
                    } else {
                        cb.onProgress("主 dex 方法数=" + hostMethods
                                + " 接近上限，改走主 dex 优先重划分兜底（验证类并入主 dex，冷类别迁出）");
                        boolean reparted = tryRepartitionFallback(entries, host.data,
                                verifyForMerge, injector, cfg, cb);
                        if (reparted) {
                            mergedVerify = true;
                        } else {
                            cb.onProgress("重划分未成功（入口闭包过大），验证 dex 改走独立 classesN.dex 塞入");
                        }
                    }
                }

                // (Application.onCreate 的 Dex 激活注入已抽为独立必跑步骤 @injectApplicationDexEntry，
                //  不再受 Provider/mergeMerge 开关与静默跳过影响)
            }

            // ---------- 2.7 Dex 激活注入（必跑，独立于 Provider 方案）----------
            // 把 activate 调用埋进目标 Application.onCreate：即便 manifest 的 provider 项
            // 被删除/改写，App 一启动走 Application 生命周期照样拉起验证。这一步不依赖
            // mergeVerifyIntoMainDex/injectTargetDex 开关，失败会明确告警，不再静默跳过装成已注入。
            injectApplicationDexEntry(entries, cfg, injector, cb);

            // ---------- 3. 塞资源 ----------
            cb.onState(InjectCallback.STATE_STUFF);
            boolean dexChanged = false;
            if (cfg.injectDex && !mergedVerify) {
                int maxDex = maxClassIndex(entries);
                String newDex = "classes" + (maxDex + 1) + ".dex";
                String bakJar = resolveSmaliJar(cfg.baksmaliJar, "INJ_BAKSMALI", "baksmali");
                String smaJar = resolveSmaliJar(cfg.smaliJar, "INJ_SMALI", "smali");
                byte[] dexBytes = buildVerifyDex(assets, cfg, bakJar, smaJar);
                putEntry(entries, newDex, dexBytes);
                dexChanged = true;
                cb.onProgress("注入 dex -> " + newDex + " (" + (dexBytes.length / 1024) + "KB)"
                        + (cfg.patchDexConfig ? " 配置已patch进dex" : ""));
            }
            // 4 个 so
            putLibs(entries, assets, cb);

            // ★ 注入后兜底校验：确认当前应用的 DH 公钥已写入产物 dex。公钥没替换时往往
            //   表现为"换应用仍显示上一次/默认公钥"，这里在重打包前硬核检查，避免产出无效包。
            if (cfg.patchDexConfig && isNz(cfg.serverPubKey)
                    && !verifyDhKeyInAllDex(entries, cfg.serverPubKey)) {
                throw new IllegalStateException("注入后兜底校验失败：当前应用(" + cfg.appId
                        + ") 的 DH 公钥未写入产物 dex，注入配置未生效。请检查 encryptKey/serverPubKey 是否有效。");
            }

            // ---------- 4. 重打包 ----------
            cb.onState(InjectCallback.STATE_REPACK);
            File unsigned = new File(out.getAbsolutePath() + ".unsigned");
            if (unsigned.exists()) {
                //noinspection ResultOfMethodCallIgnored
                unsigned.delete();
            }
            repack(entries, unsigned, cb);

            // ---------- 5. 签名 ----------
            cb.onState(InjectCallback.STATE_SIGN);
            // ★ 安装"不兼容"修复：签名 minSdk 必须用目标 APK 声明的真实 minSdkVersion。
            //   之前写死 Math.max(24, cfg.minSdk)=24，ApkSigner 收到 minSdk>=24 会跳过 v1 签名，
            //   只生成 v2/v3；而 manifest 里 minSdkVersion 仍是原值(如 21)，Android 安装时发现
            //   minSdk<24 却没有 v1 签名，直接拒绝安装，提示"安装包不兼容"。
            //   用真实 minSdk 后 ApkSigner 会补齐 v1+v2+v3 完整签名。
            int signMinSdk = injector.minSdkVersion > 0 ? injector.minSdkVersion : cfg.minSdk;
            cb.onProgress("签名：minSdk=" + signMinSdk + "（v1+v2+v3）...");
            ApkSignerUtil.sign(unsigned, out, assets.keystore,
                    assets.storePass, assets.keyAlias, assets.keyPass,
                    signMinSdk, cb);
            if (unsigned.exists()) {
                //noinspection ResultOfMethodCallIgnored
                unsigned.delete();
            }



            // ★ 注入完成后自动做「对齐自检」（等价 zipalign -c 4）。
            //   手机端没有 zipalign 命令，靠这个纯 Java 校验兜底，
            //   一旦有 STORED 条目(.so/resources.arsc)未 4 字节对齐就立刻上报，
            //   避免「应用损坏/无法安装」在真机上静默出现。
            try {
                ZipAlignVerifier.Result vr = ZipAlignVerifier.verify(out);
                cb.onProgress("[对齐自检] " + (vr.ok ? "通过" : "警告:" + vr.message));
                if (!vr.ok) {
                    throw new IllegalStateException("APK 对齐自检失败: " + vr.message);
                }
            } catch (Throwable t) {
                throw new IllegalStateException("APK 自检失败，未发布产物", t);
            }
            com.android.apksig.ApkVerifier.Result signed = new com.android.apksig.ApkVerifier.Builder(out).build().verify();
            if (!signed.isVerified()) throw new IllegalStateException("APK 签名校验失败");
            cb.onState(InjectCallback.STATE_DONE);
            cb.onProgress("注入完成 -> " + out.getAbsolutePath());
            return out;
        } catch (Exception e) {
            cb.onState(InjectCallback.STATE_ERROR);
            cb.onProgress("注入失败: " + (e.getMessage() == null ? e.toString() : e.getMessage()));
            throw new RuntimeException(e);
        } finally {
            // 清理流式解包临时目录（大文件落盘用），无论成败都删
            deleteRecursive(tmpDir);
        }
    }

    /** 递归删除目录/文件（临时解包目录清理） */
    private static void deleteRecursive(File f) {
        if (f == null || !f.exists()) {
            return;
        }
        File[] children = f.listFiles();
        if (children != null) {
            for (File c : children) {
                deleteRecursive(c);
            }
        }
        //noinspection ResultOfMethodCallIgnored
        f.delete();
    }

    /** 替换 APK 内的 launcher 图标图片资源（保留各密度尺寸）。 */
    private static void applyCustomIcon(List<Entry> entries, Config cfg, InjectCallback cb) {
        String iconPath = cfg == null ? null : cfg.customIconPath;
        if (iconPath == null || iconPath.trim().isEmpty()) {
            return;
        }
        File iconFile = new File(iconPath.trim());
        if (!iconFile.isFile()) {
            throw new IllegalStateException("自定义图标文件不存在: " + iconPath);
        }
        Bitmap userIcon = BitmapFactory.decodeFile(iconFile.getAbsolutePath());
        if (userIcon == null) {
            throw new IllegalStateException("自定义图标无法解析，请上传有效的 PNG/JPG/WEBP 图片");
        }
        // 写入注入验证登录界面的图标资源：LoginUi 会优先读取该 asset。
        try {
            ByteArrayOutputStream iconOut = new ByteArrayOutputStream();
            userIcon.compress(Bitmap.CompressFormat.PNG, 100, iconOut);
            putEntry(entries, "miaugu_custom_icon.png", iconOut.toByteArray());
            if (cb != null) cb.onProgress("上传图标已写入注入验证界面资源");
        } catch (Exception e) {
            if (cb != null) cb.onProgress("写入验证界面图标失败，继续替换桌面图标");
        }
        List<Entry> targets = new ArrayList<Entry>();
        for (Entry e : entries) {
            if (isIconImageEntry(e.name, true)) {
                targets.add(e);
            }
        }
        if (targets.isEmpty()) {
            for (Entry e : entries) {
                if (isIconImageEntry(e.name, false)) {
                    targets.add(e);
                }
            }
        }
        if (targets.isEmpty()) {
            userIcon.recycle();
            if (cb != null) cb.onProgress("未找到可替换的图标资源，跳过自定义图标");
            return;
        }
        int replaced = 0;
        for (Entry target : targets) {
            try {
                byte[] original = readEntryBytes(target);
                Bitmap originalBitmap = original == null ? null
                        : BitmapFactory.decodeByteArray(original, 0, original.length);
                int w = originalBitmap != null ? originalBitmap.getWidth() : 192;
                int h = originalBitmap != null ? originalBitmap.getHeight() : 192;
                if (originalBitmap != null) originalBitmap.recycle();
                if (w <= 0) w = 192;
                if (h <= 0) h = 192;
                Bitmap scaled = Bitmap.createScaledBitmap(userIcon, w, h, true);
                ByteArrayOutputStream bos = new ByteArrayOutputStream();
                scaled.compress(Bitmap.CompressFormat.PNG, 100, bos);
                if (scaled != userIcon) scaled.recycle();
                putEntry(entries, target.name, bos.toByteArray());
                replaced++;
            } catch (Exception e) {
                if (cb != null) cb.onProgress("图标资源替换跳过: " + target.name);
            }
        }
        userIcon.recycle();
        if (cb != null) {
            cb.onProgress("自定义应用图标已替换 " + replaced + " 个资源文件");
        }
    }

    private static boolean isIconImageEntry(String name, boolean strict) {
        if (name == null) return false;
        String lower = name.toLowerCase(Locale.ROOT);
        if (!(lower.startsWith("res/mipmap") || lower.startsWith("res/drawable"))) {
            return false;
        }
        if (!(lower.endsWith(".png") || lower.endsWith(".webp")
                || lower.endsWith(".jpg") || lower.endsWith(".jpeg"))) {
            return false;
        }
        if (!strict) {
            return lower.startsWith("res/mipmap");
        }
        String base = lower.substring(lower.lastIndexOf('/') + 1);
        return base.contains("ic_launcher") || base.contains("launcher")
                || base.contains("app_icon") || base.contains("icon")
                || base.contains("logo");
    }

    private static byte[] readEntryBytes(Entry e) throws IOException {
        if (e.data != null) return e.data;
        if (e.file == null) return null;
        ByteArrayOutputStream bos = new ByteArrayOutputStream();
        FileInputStream fis = new FileInputStream(e.file);
        byte[] buf = new byte[65536];
        int r;
        try {
            while ((r = fis.read(buf)) > 0) bos.write(buf, 0, r);
        } finally {
            fis.close();
        }
        return bos.toByteArray();
    }

    /* ---------------- 解包 ---------------- */

    private static final class Entry {
        String name;
        byte[] data;
        boolean isDir;
        /** 大文件流式落盘时的临时文件（data==null 时有效），重打包时边读边写不占内存 */
        java.io.File file;
        /** file 非 null 时的未压缩大小 */
        long size;

        Entry(String name, byte[] data, boolean isDir) {
            this.name = name;
            this.data = data;
            this.isDir = isDir;
        }

        Entry(String name, java.io.File file, long size) {
            this.name = name;
            this.data = null;
            this.isDir = false;
            this.file = file;
            this.size = size;
        }
    }

    /**
     * Dex 激活注入（必跑步骤）：把 activate 调用埋进目标 Application.onCreate。
     * <p>独立于 Provider 方案 —— 即便 manifest 的 provider 项被删除/改写，App 一启动走
     * Application 生命周期照样拉起验证。失败时明确告警（不再静默跳过假装已注入），
     * 让「Dex 里到底有没有那一行调用」在日志里一眼可见。</p>
     *
     * @param injector 已解析清单的注入器（取 applicationClass 作为兜底验证入口）
     */
    private static void injectApplicationDexEntry(List<Entry> entries, Config cfg,
                                                  ManifestInjector injector, InjectCallback cb) {
        if (cfg.injectTargetDex) {
            // Path A(目标 dex 触发注入)已把 Application 纳入 targets 一并注入，此处跳过避免重复改写
            return;
        }
        if (!cfg.injectDex) {
            // 未启用 dex 注入时无验证类可引用，无意义
            cb.onProgress("Dex激活注入跳过：config 未启用 dex 注入(注入的主验证入口仅在 manifest，删 XML 即失效)");
            return;
        }
        String appCls = (cfg.targetApplication != null
                && cfg.targetApplication.trim().length() > 0)
                ? cfg.targetApplication.trim()
                : injector.applicationClass;
        if (appCls == null || appCls.length() == 0) {
            cb.onProgress("Dex激活注入跳过：清单未声明 Application（无类可埋 activate 调用，仅剩 XML 入口）");
            return;
        }
        List<Entry> srcDexes = collectSourceDexes(entries);
        Entry appHost = findDexContainer(srcDexes, "L" + appCls.replace('.', '/') + ";");
        if (appHost == null) {
            cb.onProgress("Dex激活注入失败：Application(" + appCls
                    + ") 不在任何可见 dex（可能整包加固），未写入（仅剩 XML 入口）");
            return;
        }
        // ★ 同 dex 守卫（对齐可用版，杜绝启动闪退）：
        //   注入的 activate 调用会引用 InjectActivator，只有验证类已并入【宿主同一 dex】才安全；
        //   若验证类在别的 dex（超大包近65535无法合并、或未开合并而走独立 classesN.dex），
        //   写入将产生跨 dex 引用，启动期 Application 初始化解析不到 -> NoClassDefFoundError 闪退。
        //   此时宁可跳过该第二入口（只剩 Provider，安全自洽），也不产出必闪退的废包。
        if (countIn(appHost.data, INJECT_MARKER) <= 0) {
            cb.onProgress("Dex激活注入跳过：验证类不在宿主 dex " + appHost.name
                    + " 内（跨 dex 引用会启动闪退）。已对齐可用版：仅当验证类并入同一 dex 才注入，"
                    + "该场景由 Provider 独立 dex 自洽触发");
            return;
        }
        File dir = null;
        try {
            dir = java.nio.file.Files.createTempDirectory("miaugu-appfall").toFile();
            File appInDex = new File(dir, "app.dex");
            File appOutDex = new File(dir, "app_out.dex");
            java.nio.file.Files.write(appInDex.toPath(), appHost.data);
            boolean appInjected = Dexlib2Injector.inject(appInDex, appCls, appOutDex.getAbsolutePath());
            if (appInjected && appOutDex.exists()) {
                byte[] nb = java.nio.file.Files.readAllBytes(appOutDex.toPath());
                String structErr = dexVerifyMethodGrouping(nb);
                if (structErr == null) {
                    putEntry(entries, appHost.name, nb);
                    int refs = countIn(nb, INJECT_MARKER);
                    cb.onProgress("Dex激活注入：已往 Application(" + appCls + ").onCreate 埋入 activate 调用"
                            + "（宿主 " + appHost.name + "，引用=" + refs + " 处，删 manifest 仍触发验证）");
                } else {
                    cb.onProgress("Dex激活注入失败：Application(" + appCls + ") 方法表自检("
                            + structErr + ")，未写入（仅剩 XML 入口）");
                }
            } else {
                cb.onProgress("Dex激活注入失败：Application(" + appCls
                        + ") 无可注入 onCreate/onResume/onStart 方法，未写入（仅剩 XML 入口）");
            }
        } catch (Throwable t) {
            cb.onProgress("Dex激活注入异常(" + briefErr(t) + ")，未写入（仅剩 XML 入口）");
        } finally {
            if (dir != null) {
                deleteTree(dir);
            }
        }
    }

    /**
     * ★ 方法数超限兜底：主 dex 优先重划分后并入验证类（见 {@link RepartitionMerge}）。
     * 成功则把新主 dex 写回 classes.dex、迁出的冷类别写成 classesN.dex，返回 true。
     * 任何不可行返回 false（保持原样，由调用方走独立 dex 或跳过）。
     */
    private static boolean tryRepartitionFallback(List<Entry> entries, byte[] hostData,
                                                  byte[] verifyDex, ManifestInjector injector,
                                                  Config cfg, InjectCallback cb) {
        List<String> core = new ArrayList<String>();
        if (injector.applicationClass != null && !injector.applicationClass.trim().isEmpty()) {
            core.add(injector.applicationClass.trim());
        }
        if (cfg.targetActivity != null && !cfg.targetActivity.trim().isEmpty()) {
            core.add(cfg.targetActivity.trim());
        } else if (injector.mainActivity != null && !injector.mainActivity.trim().isEmpty()) {
            core.add(injector.mainActivity.trim());
        }
        // 验证宿主必须与入口同主 dex 才能在同 classloader 解析；其依赖在验证 dex 内自含
        core.add("load.tencent.lib.InjectProvider");
        core.add("load.tencent.lib.VerifyActivity");
        try {
            RepartitionMerge.Result res = RepartitionMerge.tryMerge(hostData, verifyDex, core);
            if (res == null) {
                return false;
            }
            String structErr = dexVerifyMethodGrouping(res.primary);
            if (structErr != null) {
                cb.onProgress("重划分后主 dex 方法表自检失败(" + structErr + ")");
                return false;
            }
            putEntry(entries, "classes.dex", res.primary);
            int idx = maxClassIndex(entries);
            for (byte[] sd : res.secondary) {
                idx++;
                putEntry(entries, "classes" + idx + ".dex", sd);
            }
            cb.onProgress("验证 dex 已并入 classes.dex（主 dex 优先重划分：冷类别迁出 "
                    + res.secondary.size() + " 条 secondary，方法数超限场景可用）");
            return true;
        } catch (Throwable t) {
            cb.onProgress("重划分合并异常(" + briefErr(t) + ")");
            return false;
        }
    }

    /**
     * 预检：统计目标 APK 解压后的总字节数（不含签名文件），用于内存安全线判断。
     * 只读 zip 目录不读内容，开销极小。
     */
    private static long unpackedSize(File apk) throws IOException {
        long total = 0;
        java.util.zip.ZipFile zf = new java.util.zip.ZipFile(apk);
        try {
            java.util.Enumeration<? extends ZipEntry> en = zf.entries();
            while (en.hasMoreElements()) {
                ZipEntry e = en.nextElement();
                if (e.isDirectory() || isSignatureFile(e.getName())) {
                    continue;
                }
                long s = e.getSize();
                if (s > 0) {
                    total += s;
                }
            }
        } finally {
            zf.close();
        }
        return total;
    }

    /**
     * ★ 解包（大文件流式落盘，不限制 APK 大小）：
     *  - dex（classes*.dex）与 AndroidManifest.xml 必须驻留内存（后续 dex 处理/清单改写都要字节）；
     *  - 其余条目超过 {@link #SPILL_THRESHOLD} 的直接流式写入临时目录，重打包时边读边写，
     *    内存占用只与 dex/清单/小文件相关，不再受整包体积约束（此前 400MB 封顶因此放开）；
     *  - 临时目录由调用方创建并在注入结束后删除。
     */
    private static List<Entry> unpack(File apk, File tmpDir, InjectCallback cb) throws IOException {
        List<Entry> list = new ArrayList<Entry>();
        ZipInputStream zis = new ZipInputStream(new java.io.BufferedInputStream(
                new java.io.FileInputStream(apk)));
        ZipEntry e;
        try {
            while ((e = zis.getNextEntry()) != null) {
                String name = e.getName();
                if (name == null || isSignatureFile(name)) {
                    continue;
                }
                if (e.isDirectory()) {
                    list.add(new Entry(name, new byte[0], true));
                    continue;
                }
                boolean keepInMemory = name.matches("classes\\d*\\.dex")
                        || MANIFEST_NAME.equals(name)
                        || e.getSize() <= SPILL_THRESHOLD;
                if (!keepInMemory) {
                    File f = new File(tmpDir, "entry_" + list.size() + "_"
                            + Integer.toHexString(name.hashCode()) + ".bin");
                    java.io.FileOutputStream fos = new java.io.FileOutputStream(f);
                    byte[] buf = new byte[65536];
                    int r;
                    long total = 0;
                    while ((r = zis.read(buf)) > 0) {
                        fos.write(buf, 0, r);
                        total += r;
                    }
                    fos.close();
                    list.add(new Entry(name, f, total));
                    continue;
                }
                ByteArrayOutputStream bos = new ByteArrayOutputStream();
                byte[] buf = new byte[8192];
                int r;
                while ((r = zis.read(buf)) > 0) {
                    bos.write(buf, 0, r);
                }
                list.add(new Entry(name, bos.toByteArray(), false));
            }
        } finally {
            zis.close();
        }
        return list;
    }

    private static byte[] takeEntry(List<Entry> entries, String name) {
        for (Entry e : entries) {
            if (e.name.equals(name)) {
                return e.data;
            }
        }
        return null;
    }

    /**
     * 清除输入包中残留的旧注入验证 dex。
     * 当输入 APK 已被注入过（再次对同一份包注入另一个应用）时，旧的 classesN.dex
     * （非本轮宿主）里会带着上一次应用的公钥/密钥配置；Android 按 dex 顺序解析类，
     * 旧类排前面会导致新注入的当前应用配置失效。这里把这类 dex 全部剔除。
     * @param host 本轮选定的注入宿主（其内的旧验证类由合并去重逻辑另行替换，不在此删）
     */
    private static int dropStaleInjectedDex(List<Entry> entries, Entry host) {
        if (entries == null || host == null) {
            return 0;
        }
        int removed = 0;
        java.util.Iterator<Entry> it = entries.iterator();
        while (it.hasNext()) {
            Entry e = it.next();
            if (e == host || e.name == null) {
                continue;
            }
            if (!e.name.matches("classes\\d*\\.dex")) {
                continue;
            }
            // 非宿主且定义了 SDK 验证类 → 判定为上一次注入残留的独立验证 dex
            if (dexDefines(e.data, INJECT_MARKER)) {
                it.remove();
                removed++;
            }
        }
        return removed;
    }

    private static void putEntry(List<Entry> entries, String name, byte[] data) {
        for (int i = 0; i < entries.size(); i++) {
            if (entries.get(i).name.equals(name)) {
                entries.get(i).data = data;
                entries.get(i).file = null;
                entries.get(i).size = 0;
                entries.get(i).isDir = false;
                return;
            }
        }
        entries.add(new Entry(name, data, false));
    }

    /** 注入后兜底校验：扫描注入产物所有 dex，确认当前应用的 DH 公钥已写入（否则注入配置可能未生效）。 */
    private static boolean verifyDhKeyInAllDex(List<Entry> entries, String expectedDhKey) {
        if (expectedDhKey == null || expectedDhKey.trim().isEmpty()) {
            return true;
        }
        String key = expectedDhKey.trim();
        for (Entry e : entries) {
            if (e.name != null && e.name.matches("classes\\d*\\.dex")) {
                if (countIn(e.data, key) > 0) {
                    return true;
                }
            }
        }
        return false;
    }

    private static int countIn(byte[] data, String needle) {
        if (data == null || needle == null || needle.isEmpty()) {
            return 0;
        }
        byte[] pat = needle.getBytes(java.nio.charset.StandardCharsets.US_ASCII);
        int cnt = 0;
        outer:
        for (int i = 0; i + pat.length <= data.length; i++) {
            for (int j = 0; j < pat.length; j++) {
                if (data[i + j] != pat[j]) {
                    continue outer;
                }
            }
            cnt++;
        }
        return cnt;
    }

    /** 计算现有 classesN.dex 的最大序号：classes.dex=1, classes2.dex=2…无则返回 1（第一个新 dex 为 classes2） */
    private static int maxClassIndex(List<Entry> entries) {
        int max = 1; // 至少存在 classes.dex
        for (Entry e : entries) {
            if (e.name != null && e.name.matches("classes\\d*\\.dex")) {
                String numPart = e.name.substring("classes".length(),
                        e.name.length() - ".dex".length());
                int idx;
                if (numPart.isEmpty()) {
                    idx = 1;
                } else {
                    try {
                        idx = Integer.parseInt(numPart);
                    } catch (NumberFormatException nfe) {
                        continue;
                    }
                }
                if (idx > max) {
                    max = idx;
                }
            }
        }
        return max;
    }

    private static void putLibs(List<Entry> entries, InjectionAssets assets, InjectCallback cb) {
        // 纯 Java 重做后不再注入任何 .so（原 libgconfig.so / libgverify.so 已全部纯 Java 化）
        // putLib 逻辑保留给未来若需额外 .so 时使用，当前传入 null 则全部跳过。
        putLib(entries, "lib/arm64-v8a/libgconfig.so", null, cb);
        putLib(entries, "lib/arm64-v8a/libgverify.so", null, cb);
        putLib(entries, "lib/armeabi-v7a/libgconfig.so", null, cb);
        putLib(entries, "lib/armeabi-v7a/libgverify.so", null, cb);
    }

    private static void putLib(List<Entry> entries, String path, byte[] data, InjectCallback cb) {
        if (data == null) {
            return;
        }
        putEntry(entries, path, data);
        if (cb != null) {
            cb.onProgress("注入 so -> " + path);
        }
    }

    /* ---------------- 重打包 ---------------- */

    private static void repack(List<Entry> entries, File out, InjectCallback cb) throws IOException {
        ZipOutputStream zos = new ZipOutputStream(new java.io.BufferedOutputStream(
                new FileOutputStream(out)));
        List<Entry> sorted = new ArrayList<Entry>(entries);
        sorted.sort(new java.util.Comparator<Entry>() {
            @Override
            public int compare(Entry a, Entry b) {
                return a.name.compareTo(b.name);
            }
        });
        // ★ zipalign 修复：Android 要求 STORED(未压缩) 条目的 data 偏移 4 字节对齐，
        //   否则安装时报"应用损坏 / 无法安装"(zipalign -c 会报 BAD)。
        //   纯 Java 下无法调用 zipalign 命令，故在对齐时用 ZipEntry 的 extra 字段
        //   精确控制 STORED 文件 data 的起始偏移。这里维护当前 zip 总写入偏移。
        long offset = 0; // 当前写入的字节偏移
        for (Entry e : sorted) {
            if (e.name == null || e.name.isEmpty()) {
                continue;
            }
            String lower = e.name.toLowerCase(Locale.ROOT);
            // ★ targetSdk>=30(Android 11+) 安装校验修复：Android 11+ 强制要求
            //   resources.arsc 未压缩(STORED)且 4 字节对齐，否则安装报 -124"与系统不兼容"。
            //   之前只对 .so 做 STORED，resources.arsc 被 DEFLATED 压缩，导致 targetSdk>=30
            //   的目标 APK 注入后装不上。现与 .so 一样按 STORED + 4 字节对齐处理。
            boolean stored = (lower.startsWith("lib/") && lower.endsWith(".so"))
                    || "resources.arsc".equals(lower);
            ZipEntry ze = new ZipEntry(e.name);
            // ★ 固定条目时间戳：保证两次注入整体字节逐字节一致（可复现）
            ze.setTime(ZIP_FIXED_TIME);

            long dataSize = e.data != null ? e.data.length : e.size;
            if (e.isDir || dataSize == 0) {
                ze.setMethod(ZipEntry.STORED);
                ze.setSize(0);
                ze.setCompressedSize(0);
                ze.setCrc(0);
                // 空目录条目的 local header 长度也计入 offset
                int lh = 30 + utf8Len(e.name);
                zos.putNextEntry(ze);
                zos.closeEntry();
                offset += lh + 12; // +12 是 STORED 空条目后 central dir 前的局部差异修正(见后)
                continue;
            }

            if (stored) {
                ze.setMethod(ZipEntry.STORED);
                ze.setSize(dataSize);
                ze.setCompressedSize(dataSize);
                CRC32 crc = new CRC32();
                if (e.data != null) {
                    crc.update(e.data);
                } else {
                    // 流式落盘条目：边读边算 CRC（STORED 必须先给出 CRC 才能写 header）
                    java.io.InputStream is = new java.io.BufferedInputStream(
                            new FileInputStream(e.file));
                    byte[] buf = new byte[65536];
                    int r;
                    try {
                        while ((r = is.read(buf)) > 0) {
                            crc.update(buf, 0, r);
                        }
                    } finally {
                        is.close();
                    }
                }
                ze.setCrc(crc.getValue());
                // data 起始偏移 = 当前 offset + 本条目 local header 长度(30 + name, 无 extra)
                int lh = 30 + utf8Len(e.name);
                long dataStart = offset + lh;
                long needPadding = (4 - (dataStart % 4)) % 4;
                if (needPadding != 0) {
                    // 用 extra 补齐 local header 长度，使 data 起始对齐 4
                    byte[] extra = new byte[(int) needPadding];
                    ze.setExtra(extra);
                }
                zos.putNextEntry(ze);
                writeEntryData(zos, e);
                zos.closeEntry();
                // 本条目实际占用 = local header(30+name+extra) + data + data descriptor(有size与crc则无descriptor)
                int extra = ze.getExtra() == null ? 0 : ze.getExtra().length;
                offset += (30 + utf8Len(e.name) + extra) + dataSize;
            } else {
                zos.putNextEntry(ze);
                writeEntryData(zos, e);
                zos.closeEntry();
                // DEFLATED 条目有 12 字节 data descriptor；偏移对 DEFLATED 不要求对齐，但仍累加
                int extra = ze.getExtra() == null ? 0 : ze.getExtra().length;
                long compLen = ze.getCompressedSize();
                offset += (30 + utf8Len(e.name) + extra) + compLen + 12;
            }
        }
        zos.finish();
        zos.close();
    }

    /** 写条目数据：内存条目直接写，落盘条目流式拷贝（不整块读入内存） */
    private static void writeEntryData(ZipOutputStream zos, Entry e) throws IOException {
        if (e.data != null) {
            zos.write(e.data);
            return;
        }
        java.io.InputStream is = new java.io.BufferedInputStream(
                new FileInputStream(e.file));
        byte[] buf = new byte[65536];
        int r;
        try {
            while ((r = is.read(buf)) > 0) {
                zos.write(buf, 0, r);
            }
        } finally {
            is.close();
        }
    }

    /** fileName 的 UTF-8 字节长度（zip local header 里 name 是 UTF-8 字节） */
    private static int utf8Len(String s) {
        try {
            return s.getBytes("UTF-8").length;
        } catch (Exception e) {
            return s.length();
        }
    }

    /* ---------------- 其它 ---------------- */

    private static File resolveOutput(File in, Config cfg) {
        if (cfg.outputApk != null && !cfg.outputApk.trim().isEmpty()) {
            return new File(cfg.outputApk.trim());
        }
        String base = in.getName();
        int dot = base.lastIndexOf('.');
        String name = (dot > 0 ? base.substring(0, dot) : base) + "-injected.apk";
        return new File(in.getParentFile(), name);
    }

    private static Map<String, String> buildPatchMap(Config cfg) {
        Map<String, String> m = new TreeMap<String, String>();
        // 这些旧值是 verify dex 内置的默认值（对应 SDK 源码 InjectActivator 常量）
        if (isNz(cfg.appKey)) {
            m.put("6432815552287156", cfg.appKey.trim());
        }
        if (isNz(cfg.home)) {
            m.put("yz.blyfw.cn", cfg.home.trim());
            m.put("https://yz.blyfw.cn", "https://" + cfg.home.trim());
        }
        m.put("1.0.0", cfg.version);
        // 服务端 DH 公钥：把 SDK 内置的 128 个 '0' 占位串替换为真实公钥（长度需 ≤ 128）
        if (isNz(cfg.serverPubKey)) {
            String zeros = "0000000000000000000000000000000000000000000000000000000000000000"
                    + "0000000000000000000000000000000000000000000000000000000000000000";
            m.put(zeros, cfg.serverPubKey.trim());
        }
        return m;
    }

    /** 整数配置 patch 映射：字段名 -> 新值（写入 verify dex 的 static_values） */
    private static Map<String, Integer> buildIntPatchMap(Config cfg) {
        Map<String, Integer> m = new TreeMap<String, Integer>();
        if (isNz(cfg.appId)) {
            try {
                m.put("APP_ID", Integer.parseInt(cfg.appId.trim()));
            } catch (NumberFormatException ignored) {
            }
        }
        m.put("NOTICE_ID", cfg.noticeId);
        m.put("SHOP_ID", cfg.shopId);
        m.put("HEART_TIME", cfg.heartTime);
        m.put("HEART_ERROR_COUNT", cfg.heartErrorCount);
        return m;
    }

    private static boolean isNz(String s) {
        return s != null && s.trim().length() > 0;
    }

    /**
     * 读取 dex 头部 method_ids_size。
     * <p>dex header 布局：magic(8)+checksum(4)+signature(20)+file_size(4)=0x20
     * +header_size(4)=0x24+endian_tag(4)+link_size(4)+link_off(4)+map_off(4)=0x30
     * +string_ids_size(4)@0x38+string_ids_off(4)
     * +type_ids_size(4)@0x40+type_ids_off(4)
     * +proto_ids_size(4)@0x48+proto_ids_off(4)
     * +field_ids_size(4)@0x50+field_ids_off(4)
     * +method_ids_size(4)@0x58+method_ids_off(4)@0x5C
     * +class_defs_size(4)@0x60...</p>
     * <p>用于判断合并后主 dex 是否超出 65535 方法上限。读不到/解码失败返回 -1。</p>
     */
    static long dexMethodCount(byte[] dex) {
        if (dex == null || dex.length < 0x60 + 8) {
            return -1;
        }
        // 校验 magic: dex\n035/037/038/039
        if (dex[0] != 'd' || dex[1] != 'e' || dex[2] != 'x' || dex[3] != '\n') {
            return -1;
        }
        // method_ids_size 位于偏移 0x58
        return readUnsignedIntLE(dex, 0x58) & 0xFFFFFFFFL;
    }

    /**
         * 纯合并（零改写）：把 addDex 里的类追加合并进 hostDex，不修改 host 任何已有类/方法/指令。
         * 等价于"buffer 只做增量"，target 类原样保留。返回合并后的 dex；失败返回 null。
         */
        static byte[] dexlib2MergeOnly(byte[] hostDex, byte[] addDex) {
            File h = null, a = null, m = null;
            try {
                h = java.nio.file.Files.createTempFile("mh-", ".dex").toFile();
                a = java.nio.file.Files.createTempFile("ma-", ".dex").toFile();
                java.nio.file.Files.write(h.toPath(), hostDex);
                java.nio.file.Files.write(a.toPath(), addDex);
                org.jf.dexlib2.dexbacked.DexBackedDexFile hd =
                        org.jf.dexlib2.DexFileFactory.loadDexFile(h, org.jf.dexlib2.Opcodes.getDefault());
                org.jf.dexlib2.dexbacked.DexBackedDexFile ad =
                        org.jf.dexlib2.DexFileFactory.loadDexFile(a, org.jf.dexlib2.Opcodes.getDefault());
                java.util.Map<String, org.jf.dexlib2.iface.ClassDef> hm =
                        new java.util.LinkedHashMap<String, org.jf.dexlib2.iface.ClassDef>();
                for (org.jf.dexlib2.iface.ClassDef cd : hd.getClasses()) {
                    hm.put(cd.getType(), cd);
                }
                // ★ 本次注入的验证类视为唯一权威：用它覆盖 host 中同名的旧验证类，
                //   避免已注入过的输入包里残留上一次应用的公钥配置。
                for (org.jf.dexlib2.iface.ClassDef cd : ad.getClasses()) {
                    hm.put(cd.getType(), org.jf.dexlib2.immutable.ImmutableClassDef.of(cd));
                }
                java.util.List<org.jf.dexlib2.iface.ClassDef> outs =
                        new java.util.ArrayList<org.jf.dexlib2.iface.ClassDef>(hm.values());
                m = java.nio.file.Files.createTempFile("mm-", ".dex").toFile();
                org.jf.dexlib2.DexFileFactory.writeDexFile(m.getAbsolutePath(),
                        new org.jf.dexlib2.immutable.ImmutableDexFile(hd.getOpcodes(), outs));
                return java.nio.file.Files.readAllBytes(m.toPath());
            } catch (Throwable t) {
                return null;
            } finally {
                if (h != null) h.delete();
                if (a != null) a.delete();
                if (m != null) m.delete();
            }
        }

        private static Entry firstEntryNamed(List<Entry> entries, String name) {
            for (Entry e : entries) {
                if (name.equals(e.name)) {
                    return e;
                }
            }
            return null;
        }

        /**
         * dex 结构自检：用 dexlib2 扫描每个 class 的 direct/virtual 方法，
     * 仅校验 ART 真正要求的「direct 段内部索引单调递增、virtual 段内部单调递增」。
     * <p>注意：ART 并不要求 maxDirect < minVirtual。方法索引在 method_ids 表中是全局排序的，
     * 一个类的 virtual 方法完整索引常落于其它类的 direct 索引之间，这是完全合法的 dex
     * （真实 APK 有大量此类）。因此只检查段内单调，绝不判 maxD<minV（否则误报炸真包）。</p>
     * 返回 null 表示通过；否则返回首处违规描述。
     */
    static String dexVerifyMethodGrouping(byte[] dex) {
        if (dex == null) {
            return "dex 为空";
        }
        File f = null;
        try {
            f = java.nio.file.Files.createTempFile("dexchk-", ".dex").toFile();
            java.nio.file.Files.write(f.toPath(), dex);
            org.jf.dexlib2.dexbacked.DexBackedDexFile d =
                    org.jf.dexlib2.DexFileFactory.loadDexFile(f, org.jf.dexlib2.Opcodes.getDefault());
            for (org.jf.dexlib2.iface.ClassDef cd : d.getClasses()) {
                long lastD = -1;
                for (org.jf.dexlib2.iface.Method m : cd.getDirectMethods()) {
                    long idx = ((org.jf.dexlib2.dexbacked.DexBackedMethod) m).methodIndex;
                    if (idx < lastD) {
                        return "类 " + cd.getType() + " direct 方法索引非递增: " + idx + "<" + lastD;
                    }
                    lastD = idx;
                }
                long lastV = -1;
                for (org.jf.dexlib2.iface.Method m : cd.getVirtualMethods()) {
                    long idx = ((org.jf.dexlib2.dexbacked.DexBackedMethod) m).methodIndex;
                    if (idx < lastV) {
                        return "类 " + cd.getType() + " virtual 方法索引非递增: " + idx + "<" + lastV;
                    }
                    lastV = idx;
                }
            }
            return null;
        } catch (Throwable t) {
            return "dex 自检异常: " + briefErr(t);
        } finally {
            if (f != null) {
                //noinspection ResultOfMethodCallIgnored
                f.delete();
            }
        }
    }

    /** 读 dex 内小端 u4 */
    private static long readUnsignedIntLE(byte[] b, int off) {
        return (b[off] & 0xFFL)
                | ((b[off + 1] & 0xFFL) << 8)
                | ((b[off + 2] & 0xFFL) << 16)
                | ((b[off + 3] & 0xFFL) << 24);
    }

    /**
     * 取验证 dex 字节并（可选）把 appId/appKey/noticeId/shopId/heartTime/home/serverPubKey
     * patch 进 dex（字符串 + <clinit>整数 双路径），返回可直接放入 APK 的 dex 字节。
     */
    static byte[] buildVerifyDex(InjectionAssets assets, Config cfg,
                                 String bakJar, String smaJar) {
        byte[] dexBytes = assets.verifyDex;
        if (cfg.patchDexConfig) {
            Map<String, String> strMap = buildPatchMap(cfg);
            // ★ DH 公钥：SDK 内置的默认公钥是一段 DER-encoded 的 1114 位十六进制串
            //   （形如 308202293082011b...），不是之前以为的 128 个 '0'。必须把 dex 里
            //   真实存在的默认串替换为当前应用的 serverPubKey，否则注入的公钥永远停留在
            //   SDK 默认值（表现为换应用后仍是上一次/默认的公钥）。
            if (isNz(cfg.serverPubKey)) {
                String embedded = findEmbeddedDhKey(dexBytes);
                if (embedded != null && !embedded.equals(cfg.serverPubKey.trim())) {
                    strMap.put(embedded, cfg.serverPubKey.trim());
                }
            }
            Map<String, Integer> ints = buildIntPatchMap(cfg);
            String host = cfg.home != null ? cfg.home.trim() : "";
            try {
                dexBytes = DexStringRebuilder.rebuild(dexBytes, strMap,
                        "yz.blyfw.cn", host, ints, bakJar, smaJar,
                        DexlibRunner.asTriggerRunner(), null);
            } catch (Throwable t) {
                // smali 重建失败（工具缺失等）时退回原地覆写（仅对"新串≤旧串"有效）
                throw new IllegalStateException("验证 DEX 重建失败，已停止注入", t);
            }
            // 整数 patch 双保险：d8/dx 生成的 dex 字段初始值在 <clinit> 的 const 指令里
            // （static_values 为空），老式 dex 则在 static_values 里，两种都尝试。
            dexBytes = DexConfigPatch.patchStaticInts(dexBytes,
                    "Lload/tencent/lib/InjectActivator;", ints);
            dexBytes = DexConfigPatch.patchClinitInts(dexBytes,
                    "Lload/tencent/lib/InjectActivator;", ints);
        }
        DexConfigVerifier.verify(dexBytes, cfg);
        return dexBytes;
    }

    /**
     * 从 verify dex 里提取 SDK 内置的默认 DH 公钥串（DER-encoded 十六进制，形如
     * 308202293082011b...）。dex 的字符串常量以 ASCII 连续符存在，取其中以 "3082"
     * 开头的最长一段即默认公钥。找不到返回 null。
     */
    private static String findEmbeddedDhKey(byte[] dex) {
        if (dex == null || dex.length == 0) {
            return null;
        }
        String best = null;
        int n = dex.length;
        int i = 0;
        while (i < n) {
            int b = dex[i] & 0xFF;
            if ((b >= '0' && b <= '9') || (b >= 'a' && b <= 'f') || (b >= 'A' && b <= 'F')) {
                int j = i;
                StringBuilder sb = new StringBuilder();
                while (j < n) {
                    int c = dex[j] & 0xFF;
                    if ((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F')) {
                        sb.append((char) c);
                        j++;
                    } else {
                        break;
                    }
                }
                String run = sb.toString();
                if (run.length() > 100 && run.startsWith("3082") && (best == null || run.length() > best.length())) {
                    best = run;
                }
                i = j;
            } else {
                i++;
            }
        }
        return best;
    }

    /** 用逗号连接注入入口，用于日志 */
    private static String join(List<String> list) {
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < list.size(); i++) {
            if (i > 0) {
                sb.append(", ");
            }
            sb.append(list.get(i));
        }
        return sb.toString();
    }

    /**
     * ★ 独立 dex 快速通道：用进程内 dexlib2（Dexlib2Injector）直接改内存里的 dex，
     * 省掉整包 baksmali→smali→baksmali 的文本往返（几万个 .smali 文件 IO）与两趟子进程。
     * 仅当唯一入口是主 Activity（无 Application 附加触发）时启用，保证与整包方案行为一致。
     *
     * @return 注入后的 dex 字节；不适用/入口类不存在/任何异常一律返回 null（触发回退）
     */
    private static byte[] fastInjectDexlib2(byte[] dex, List<String> targets) {
        if (dex == null || targets == null || targets.isEmpty()) {
            return null;
        }
        File dir = null;
        try {
            dir = java.nio.file.Files.createTempDirectory("miaugu-dexlib2").toFile();
            File in = new File(dir, "in.dex");
            File out = new File(dir, "out.dex");
            byte[] cur = dex;
            boolean any = false;
            for (int i = 0; i < targets.size(); i++) {
                String cls = targets.get(i);
                if (cls == null || cls.trim().isEmpty()) {
                    continue;
                }
                java.nio.file.Files.write(in.toPath(), cur);
                boolean ok = Dexlib2Injector.inject(in, cls.trim(), out.getAbsolutePath());
                if (ok && out.exists()) {
                    cur = java.nio.file.Files.readAllBytes(out.toPath());
                    any = true;
                    continue;
                }
                // 首个（主 Activity）必须注入成功，否则整体回退整包方案；
                // 后续附加入口（如 Application）失败则静默跳过，保留已注入结果。
                if (i == 0) {
                    return null;
                }
            }
            return any ? cur : null;
        } catch (Throwable t) {
            // 任何失败都回退整包 baksmali/smali 安全方案
            return null;
        } finally {
            if (dir != null) {
                deleteTree(dir);
            }
        }
    }

    /** 简洁异常描述（避免刷一整屏堆栈） */
    private static String briefErr(Throwable t) {
        String m = t.getMessage();
        return (m == null || m.trim().isEmpty())
                ? t.getClass().getSimpleName()
                : m.trim().replace('\n', ' ');
    }

    /** 递归删除目录/文件（快通道临时目录） */
    private static void deleteTree(File f) {
        if (f == null || !f.exists()) {
            return;
        }
        if (f.isDirectory()) {
            File[] kids = f.listFiles();
            if (kids != null) {
                for (File k : kids) {
                    deleteTree(k);
                }
            }
        }
        //noinspection ResultOfMethodCallIgnored
        f.delete();
    }

    /** dexlib2 原生「触发注入 + 验证类合并」，返回合并后字节；失败返回 null（由调用方回退）。 */
    private static byte[] dexlib2Merge(byte[] hostDex, byte[] verifyDex, List<String> targets) {
        File dir = null;
        try {
            dir = java.nio.file.Files.createTempDirectory("miaugu-merge").toFile();
            File in = new File(dir, "host.dex");
            File out = new File(dir, "merged.dex");
            java.nio.file.Files.write(in.toPath(), hostDex);
            Dexlib2Injector.injectAndMerge(in, verifyDex, targets, out.getAbsolutePath());
            if (!out.exists()) {
                return null;
            }
            byte[] bytes = java.nio.file.Files.readAllBytes(out.toPath());
            // 方法数回退：合并后超 65535 上限则 dex 非法，交给调用方走独立方案
            if (dexMethodCount(bytes) > 65000L) {
                return null;
            }
            return bytes;
        } catch (Throwable t) {
            return null;
        } finally {
            if (dir != null) {
                deleteTree(dir);
            }
        }
    }

    /** 用 dexlib2 判断某 dex 是否定义指定类描述符（如 Lcom/foo/DisplayActivity;）。读不到返回 false。 */
    private static boolean dexDefines(byte[] dex, String typeDesc) {
        if (dex == null || dex.length == 0 || typeDesc == null) {
            return false;
        }
        File f = null;
        try {
            f = java.nio.file.Files.createTempFile("dexscan-", ".dex").toFile();
            java.nio.file.Files.write(f.toPath(), dex);
            org.jf.dexlib2.dexbacked.DexBackedDexFile d =
                    org.jf.dexlib2.DexFileFactory.loadDexFile(f, org.jf.dexlib2.Opcodes.getDefault());
            for (org.jf.dexlib2.iface.ClassDef cd : d.getClasses()) {
                if (cd.getType().equals(typeDesc)) {
                    return true;
                }
            }
            return false;
        } catch (Throwable t) {
            return false;
        } finally {
            if (f != null) {
                //noinspection ResultOfMethodCallIgnored
                f.delete();
            }
        }
    }

    /** 收集原包自带的 classesN.dex（按序号升序），供「入口在哪个 dex 就到哪个 dex 注入」。 */
    private static List<Entry> collectSourceDexes(List<Entry> entries) {
        List<Entry> out = new ArrayList<Entry>();
        for (Entry e : entries) {
            if (e.name != null && e.name.matches("classes\\d*\\.dex")) {
                out.add(e);
            }
        }
        java.util.Collections.sort(out, new Comparator<Entry>() {
            @Override
            public int compare(Entry a, Entry b) {
                return classIndex(a.name) - classIndex(b.name);
            }
        });
        return out;
    }

    private static int classIndex(String name) {
        String num = name.substring("classes".length(), name.length() - ".dex".length());
        if (num.isEmpty()) {
            return 1;
        }
        try {
            return Integer.parseInt(num);
        } catch (NumberFormatException nfe) {
            return 1;
        }
    }

    /** 在若干 dex 中找定义某类描述符的那个（找不到返回 null）。 */
    private static Entry findDexContainer(List<Entry> dexes, String typeDesc) {
        for (Entry e : dexes) {
            if (dexDefines(e.data, typeDesc)) {
                return e;
            }
        }
        return null;
    }

    /**
     * 无合并时的触发注入：先试进程内 dexlib2 快通道（单入口），失败回退整包 baksmali/smali。
     * <p>注意：{@link DexTriggerInjector} 的整包方案会抛受检 {@link IOException}，
     * 本方法只捕获并转发（错误信息被上层 run() 的 catch(Exception) 统一处理）。
     * @return 注入后的 dex 字节；不应返回 null（极端失败会抛出）
     */
    private static byte[] injectTrigger(byte[] dex, List<String> targets,
                                        String bakJar, String smaJar) {
        byte[] fast = fastInjectDexlib2(dex, targets);
        if (fast != null) {
            return fast;
        }
        try {
            return DexTriggerInjector.inject(dex, targets, bakJar, smaJar,
                    DexlibRunner.asTriggerRunner(), null);
        } catch (IOException io) {
            throw new IllegalStateException("触发注入失败: " + io.getMessage(), io);
        }
    }

    /** 解析 smali/baksmali jar 路径：显式配置 > 环境变量 > 工程自带 tool-bins > /workspace 默认工具链 */
    private static String resolveSmaliJar(String configured, String envName, String jarName) {
        if (isNz(configured)) {
            return configured.trim();
        }
        String env = System.getenv(envName);
        if (isNz(env)) {
            return env.trim();
        }
        String home = System.getenv("INJ_SMALI_HOME");
        if (!isNz(home)) {
            // 探测工程自带的 tool-bins/smali（自包含优先）
            File local = new File(System.getProperty("user.dir"), "tool-bins/smali/" + jarName + ".jar");
            if (local.exists()) {
                return local.getAbsolutePath();
            }
        }
        String root = isNz(home) ? home.trim() : "/workspace/MYL/tool-bins/smali";
        return root + "/" + jarName + ".jar";
    }

    private static final class NoopCallback implements InjectCallback {
        @Override
        public void onProgress(String message) {
        }

        @Override
        public void onState(int state) {
        }
    }
}