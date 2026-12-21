package com.miaugu.injector.engine;

import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.List;

/**
 * 目标 Dex 触发注入器：在目标 APK 主 dex（classes.dex）的主 Activity 的
 * {@code onCreate} 里追加一行静态调用，使 App 一启动即弹出卡密验证窗。
 *
 * <p>实现基于 baksmali + smali 做无损拆分/重组（已在桌面链路验证，dex 头 checksum/signature 自动重算、
 * 方法数不变）。新增的一行：</p>
 * <pre>
 *   invoke-static {p0}, Lload/tencent/lib/InjectActivator;->activate(Landroid/content/Context;)Z
 * </pre>
 * <ul>
 *   <li>{@code p0} = onCreate 的 this（Activity，本身即 Context），无需新增寄存器。</li>
 *   <li>{@code activate} 首次调用会初始化配置并 {@code StaticActivity.Start(context)} 弹出验证窗。</li>
 *   <li>忽略返回值（不写 move-result），不占用、不覆盖目标方法任何已有寄存器。</li>
 * </ul>
 *
 * <p>baksmali/smali 通过子进程运行（可注入自定义 {@link Runner}；桌面默认 {@code java -jar}），
 * 因此引擎本身保持纯 Java，可在桌面与（配置了 JVM/dalvikvm 的）设备上跑。smali 产物目录由调用方提供。</p>
 */
public final class DexTriggerInjector {

    private DexTriggerInjector() {
    }

    /** 要插入的一行触发调用（目标主 Activity 的 onCreate，this 即 Context） */
    public static final String ACTIVATE_CALL =
            "invoke-static {p0}, Lload/tencent/lib/InjectActivator;->activate(Landroid/content/Context;)Z";

    /** 子进程运行回调 */
    public interface Runner {
        /** 运行一组命令并返回 stdout；非 0 退出码抛 IOException */
        String run(List<String> cmd) throws IOException;
    }

    /** 桌面默认 Runner：{@code java -jar <jar> <args...>} */
    public static final class JavaJarRunner implements Runner {
        private final String javaBin;

        public JavaJarRunner() {
            this(javaBinFromEnv());
        }

        public JavaJarRunner(String javaBin) {
            this.javaBin = javaBin == null || javaBin.isEmpty() ? "java" : javaBin;
        }

        @Override
        public String run(List<String> cmd) throws IOException {
            List<String> full = new ArrayList<String>();
            full.add(javaBin);
            if (cmd.size() >= 1) {
                full.add("-jar");
            }
            full.addAll(cmd);
            return exec(full);
        }
    }

    private static String javaBinFromEnv() {
        String j = System.getenv("INJ_JAVA");
        if (j != null && !j.isEmpty()) {
            return j;
        }
        return "java";
    }

    private static String exec(List<String> cmd) throws IOException {
        StringBuilder out = new StringBuilder();
        Process p = new ProcessBuilder(cmd).redirectErrorStream(true).start();
        try (InputStream is = p.getInputStream()) {
            byte[] buf = new byte[8192];
            int r;
            while ((r = is.read(buf)) > 0) {
                out.append(new String(buf, 0, r, StandardCharsets.UTF_8));
            }
        }
        int code;
        try {
            code = p.waitFor();
        } catch (InterruptedException ie) {
            Thread.currentThread().interrupt();
            throw new IOException("interrupted", ie);
        }
        if (code != 0) {
            String msg = out.toString().trim();
            if (msg.length() > 400) {
                msg = msg.substring(0, 400) + "...";
            }
            throw new IOException("命令失败(exit=" + code + "): " + msg);
        }
        return out.toString().trim();
    }

    /**
     * 对目标主 dex 注入触发调用。
     *
     * @param targetDex         原始 classes.dex 字节
     * @param mainActivityClass 主 Activity 完整类名（点分隔，如 app.greyshirts.firewall.ui.ActivityPager）
     * @param baksmaliJar       baksmali.jar 路径
     * @param smaliJar          smali.jar 路径
     * @param runner            子进程运行器
     * @param workDir           临时工作目录（存放 smali 中间产物）
     * @return 注入后的 classes.dex 字节
     */
    public static byte[] inject(byte[] targetDex, String mainActivityClass,
                                String baksmaliJar, String smaliJar,
                                Runner runner, File workDir) throws IOException {
        List<String> classes = new ArrayList<String>(2);
        classes.add(mainActivityClass);
        return inject(targetDex, classes, baksmaliJar, smaliJar, runner, workDir);
    }

    /**
     * 对目标主 dex 注入触发调用（支持多入口）。
     * <p>首个类（主 Activity）是必选的，smali 缺失会抛异常；其余类（如 Application）
     * 尽力而为：dex 里能找到就注入 onCreate，找不到则静默跳过，不影响结果。</p>
     *
     * @param targetDex     原始 classes.dex 字节
     * @param targetClasses 待注入的完整类名列表（点分隔；首个为主 Activity）
     * @param baksmaliJar   baksmali.jar 路径
     * @param smaliJar      smali.jar 路径
     * @param runner        子进程运行器
     * @param workDir       临时工作目录（存放 smali 中间产物），可空则自动创建
     * @return 注入后的 classes.dex 字节
     */
    public static byte[] inject(byte[] targetDex, List<String> targetClasses,
                                String baksmaliJar, String smaliJar,
                                Runner runner, File workDir) throws IOException {
        return injectWithExtraDex(targetDex, null, targetClasses,
                baksmaliJar, smaliJar, runner, workDir);
    }

    /**
     * 对目标主 dex 注入触发调用，并可选地把一个额外的 dex（如验证库 verify_classes2.dex）
     * <b>合并进主 classes.dex</b>。合并后验证类与主 Activity 位于同一 dex、同一 classloader，
     * 可彻底避免目标使用自定义 DexClassLoader / 加固壳时单独塞 classes2.dex 不被加载导致的
     * {@code NoClassDefFoundError} / {@code ClassNotFoundException}。
     *
     * <p>实现：baksmali 目标主 dex 与 mergeDex 到同一 smali 目录，再一次性 smali 重组。
     * 触发调用与合并互不干扰，mian 的 onCreate 注入与 InjectActivator 类共存于产物 dex。</p>
     *
     * @param mergeDex 要并入主 dex 的字节（可为 null 表示不合并）
     */
    public static byte[] injectWithExtraDex(byte[] targetDex, byte[] mergeDex,
                                            List<String> targetClasses,
                                            String baksmaliJar, String smaliJar,
                                            Runner runner, File workDir) throws IOException {
        if (targetDex == null || targetDex.length == 0) {
            throw new IllegalArgumentException("目标 dex 为空");
        }
        if (targetClasses == null || targetClasses.isEmpty()) {
            throw new IllegalStateException("未指定注入入口，无法做触发注入");
        }
        String mainActivityClass = targetClasses.get(0);
        if (mainActivityClass == null || mainActivityClass.trim().isEmpty()) {
            throw new IllegalStateException("未解析到主 Activity，无法做触发注入");
        }
        if (runner == null) {
            runner = new JavaJarRunner();
        }
        if (workDir == null) {
            workDir = Files.createTempDirectory("miaugu-inject-dex").toFile();
        }
        createDirs(workDir);

        Path dexFile = new File(workDir, "classes.dex").toPath();
        Path outDir = new File(workDir, "smali-out").toPath();

        // 1. 写原始 dex
        Files.write(dexFile, targetDex);

        // 2. baksmali 拆分
        if (outDir.toFile().exists()) {
            deleteRecursive(outDir.toFile());
        }
        runner.run(args("d", baksmaliJar, dexFile.toString(), "-o", outDir.toString()));

        // 2.5 把 mergeDex 反汇编后合并进同一 smali 目录（验证类与主 dex 同源）
        if (mergeDex != null && mergeDex.length > 0) {
            Path mergeFile = new File(workDir, "merge.dex").toPath();
            Files.write(mergeFile, mergeDex);
            Path mergeOut = new File(workDir, "smali-merge").toPath();
            if (mergeOut.toFile().exists()) {
                deleteRecursive(mergeOut.toFile());
            }
            runner.run(args("d", baksmaliJar, mergeFile.toString(), "-o", mergeOut.toString()));
            mergeSmaliDirs(mergeOut, outDir);
        }

        // 3. 逐个定位 smali，注入 onCreate（主入口缺失抛异常，其余跳过）
        boolean changed = false;
        for (int i = 0; i < targetClasses.size(); i++) {
            String cls = targetClasses.get(i);
            if (cls == null || cls.trim().isEmpty()) {
                continue;
            }
            String smaliRel = cls.replace('.', '/') + ".smali";
            File smaliFile = outDir.resolve(smaliRel).toFile();
            if (!smaliFile.exists()) {
                if (i == 0) {
                    throw new IllegalStateException("主入口 smali 不存在: " + smaliRel
                            + "（请核对 cfg.targetActivity）");
                }
                continue; // 附加入口（如 Application）找不到则跳过
            }
            boolean c = patchOnCreate(smaliFile.toPath());
            changed |= c;
        }

        // 4. smali 重组
        Path newDex = new File(workDir, "classes-patched.dex").toPath();
        if (newDex.toFile().exists()) {
            //noinspection ResultOfMethodCallIgnored
            newDex.toFile().delete();
        }
        runner.run(args("a", smaliJar, outDir.toString(), "-o", newDex.toString()));

        byte[] result = Files.readAllBytes(newDex);
        if (!changed) {
            // 注入未生效（例如已存在调用），仍返回重组后的 dex，保持原样
        }
        return result;
    }

    /** 把 mergeOut 目录下所有 smali 文件拷贝进 outDir（覆盖同路径），合并两个 smali 树 */
    private static void mergeSmaliDirs(Path src, Path dst) throws IOException {
        java.util.Iterator<Path> it;
        try (java.util.stream.Stream<Path> s = Files.walk(src)) {
            it = s.iterator();
            while (it.hasNext()) {
                Path p = it.next();
                if (!Files.isRegularFile(p)) {
                    continue;
                }
                Path rel = src.relativize(p);
                Path target = dst.resolve(rel);
                if (target.getParent() != null) {
                    Files.createDirectories(target.getParent());
                }
                Files.copy(p, target, java.nio.file.StandardCopyOption.REPLACE_EXISTING);
            }
        }
    }

    /**
     * 在 smali 文件的 onCreate/onResume 里，于首个 {@code invoke-super ...->onCreate/onResume(...)}
     * 之后各插入一行触发调用。
     * <p>activate() 幂等：验证成功后不再重复弹窗，故 onResume 重复触发只是 no-op，双分支安全无副作用。</p>
     *
     * @return 是否完成插入（已存在/无匹配方法则返回 false 且不改动）
     */
    static boolean patchOnCreate(Path smali) throws IOException {
        List<String> lines = Files.readAllLines(smali, StandardCharsets.UTF_8);
        boolean inLifecycle = false;
        boolean inserted = false;        // 至少注入过一次（返回给调用方）
        boolean insertedInMethod = false; // 当前生命周期方法内是否已注入（每个方法各注入一条）
        boolean already = false;
        List<String> out = new ArrayList<String>(lines.size() + 8);

        for (String line : lines) {
            String t = line.trim();
            if (t.startsWith(".method")
                    && (t.contains("onCreate(") || t.contains("onResume("))
                    && t.contains(")V")) {
                inLifecycle = true;
                insertedInMethod = false;
            } else if (inLifecycle && t.equals(".end method")) {
                inLifecycle = false;
                insertedInMethod = false;
            }

            out.add(line);

            if (!inLifecycle || insertedInMethod || already) {
                continue;
            }
            if (t.contains("InjectActivator") && t.contains("activate")) {
                already = true;
                continue;
            }
            // 找到 onCreate/onResume 首条 invoke-super（生命周期方法里通常是 super.xxx()），
            // 立即在其后注入。两个方法都会各注入一条；activate() 幂等不会重复弹窗。
            if (t.startsWith("invoke-super")
                    && (t.contains("->onCreate(") || t.contains("->onResume("))) {
                // 追加注释与触发调用（与调用的缩进保持一致）
                String indent = indentOf(line);
                out.add("");
                out.add(indent + "# miaugu-inject: verify on launch");
                out.add(indent + ACTIVATE_CALL);
                out.add("");
                insertedInMethod = true;
                inserted = true;
            }
        }
        if (inserted && !already) {
            Files.write(smali, out, StandardCharsets.UTF_8);
            return true;
        }
        return false;
    }

    private static String indentOf(String line) {
        int i = 0;
        while (i < line.length() && (line.charAt(i) == ' ' || line.charAt(i) == '\t')) {
            i++;
        }
        return line.substring(0, i);
    }

    /* ---------------- 工具 ---------------- */

    /** 组装子进程参数：{jar, mode, rest...}，由 Runner 统一补 java -jar 前缀 */
    private static List<String> args(String mode, String jar, String... rest) {
        List<String> l = new ArrayList<String>(2 + rest.length);
        l.add(jar);
        l.add(mode);
        for (String s : rest) {
            l.add(s);
        }
        return l;
    }

    private static void createDirs(File d) {
        if (!d.exists()) {
            //noinspection ResultOfMethodCallIgnored
            d.mkdirs();
        }
    }

    private static void deleteRecursive(File f) throws IOException {
        if (!f.exists()) {
            return;
        }
        if (f.isDirectory()) {
            for (File c : f.listFiles()) {
                deleteRecursive(c);
            }
        }
        //noinspection ResultOfMethodCallIgnored
        f.delete();
    }
}