package com.miaugu.injector.engine;

import java.io.File;
import java.io.IOException;
import java.lang.reflect.InvocationTargetException;
import java.lang.reflect.Method;
import java.net.URL;
import java.net.URLClassLoader;

/**
 * 进程内 Runner：直接以当前 JVM(桌面) 或 ART(Android) 运行 baksmali/smali 的 Main.main，
 * 不再 {@code java -jar} 子进程，不 Permission denied；也不依赖设备上有 java 命令。
 *
 * <h3>工具来源</h3>
 * <ul>
 *   <li><b>Android(ART)</b>：官方 smali.jar 与 baksmali.jar 各自内嵌不同版本的
 *       dexlib2/guava，因此做成两个独立 dex（baksmali.dex、smali.dex，各自自带库，
 *       原 {@code org.jf.*} 包名），分别用独立的 {@code DexClassLoader} 加载，
 *      {@code System.exit} 全部重指向不入栈的 {@code org.jf.baksmali.NoExit} 避免杀进程，
 *       放进 assets，启动解压后反射调用 Main.main。不跑子进程。</li>
 *   <li><b>桌面(JVM)</b>：工具是普通 .class jar，用 child-first URLClassLoader 加载隔离
 *       baksmali 与 smali 各自 jar 内的 dexlib2/guava 版本。</li>
 * </ul>
 *
 * <p>调用格式与 {@code Main.main(args)} 一致：baksmali 传 {@code d in.dex -o out/}，
 * smali 传 {@code a out/ -o out.dex}。</p>
 */
public final class DexlibRunner {

    private DexlibRunner() {
    }

    /** 当前是否为 Android */
    private static final boolean IS_ANDROID = detectAndroid();

    /** Android baksmali / smali 插件 dex 的 classloader。
     * 注意：官方 smali.jar 与 baksmali.jar 各自内嵌了不同版本的 dexlib2/guava，
     * 不能合并成单个 dex，必须各自独立 dex + 独立 DexClassLoader（与桌面 child-first 隔离一致）。 */
    private static String androidBakPath = null;
    private static String androidSmaPath = null;
    private static String androidOptDir = null;
    private static ClassLoader bakLoader = null;
    private static ClassLoader smaLoader = null;

    /** 设置 Android 插件 dex 路径与优化目录（注入 App 启动时从 assets 解压后调用） */
    public static void initAndroidPlugin(String baksmaliDex, String smaliDex, String optDir) {
        androidBakPath = baksmaliDex;
        androidSmaPath = smaliDex;
        androidOptDir = optDir;
        bakLoader = null;
        smaLoader = null;
    }

    private static boolean detectAndroid() {
        try {
            Class.forName("android.os.Build");
            return true;
        } catch (Throwable t) {
            return false;
        }
    }

    /** 适配 {@link DexTriggerInjector.Runner}。cmd = [jar(dex 路径), mode("a"/"d"), args...] */
    public static DexTriggerInjector.Runner asTriggerRunner() {
        return cmd -> {
            if (cmd == null || cmd.size() < 2) {
                throw new IOException("dex 工具命令不完整: " + cmd);
            }
            String tool = cmd.get(0);   // jar 或 dex 插件路径
            String mode = cmd.get(1);   // "a"(assemble/smali) 或 "d"(disassemble/baksmali)
            String[] args = new String[cmd.size() - 2];
            for (int i = 2; i < cmd.size(); i++) {
                args[i - 2] = cmd.get(i);
            }
            if ("a".equals(mode)) {
                invokeSmali(tool, args);
            } else if ("d".equals(mode)) {
                invokeBaksmali(tool, args);
            } else {
                throw new IOException("未知 dex 工具模式: " + mode);
            }
            return "";
        };
    }

    /** baksmali：{@code d <dex> -o <smaliDir>} */
    public static void baksmali(String tool, String... args) throws IOException {
        invokeBaksmali(tool, args);
    }

    /** smali：{@code a <smaliDir> -o <dex>} */
    public static void smali(String tool, String... args) throws IOException {
        invokeSmali(tool, args);
    }

    private static void invokeSmali(String tool, String... args) throws IOException {
        // smali 2.5.2 要求首个参数为命令标识：assemble(ass,as,a)
        String[] full = withFirst("a", args);
        if (IS_ANDROID) {
            invokeClass(getSmaLoader(), "org.jf.smali.Main", full);
        } else {
            invokeClass(childFirst(tool), "org.jf.smali.Main", full);
        }
    }

    private static void invokeBaksmali(String tool, String... args) throws IOException {
        // baksmali 2.5.2 要求首个参数为命令标识：disassemble(dis,d)
        String[] full = withFirst("d", args);
        if (IS_ANDROID) {
            invokeClass(getBakLoader(), "org.jf.baksmali.Main", full);
        } else {
            invokeClass(childFirst(tool), "org.jf.baksmali.Main", full);
        }
    }

    private static String[] withFirst(String first, String[] rest) {
        String[] out = new String[rest.length + 1];
        out[0] = first;
        System.arraycopy(rest, 0, out, 1, rest.length);
        return out;
    }

    /** Android：懒加载单个插件 dex 的 classloader（baksmali/smali 各自独立） */
    private static synchronized ClassLoader getBakLoader() throws IOException {
        if (bakLoader == null) {
            bakLoader = androidDexLoader(androidBakPath);
        }
        return bakLoader;
    }

    private static synchronized ClassLoader getSmaLoader() throws IOException {
        if (smaLoader == null) {
            smaLoader = androidDexLoader(androidSmaPath);
        }
        return smaLoader;
    }

    private static ClassLoader androidDexLoader(String path) throws IOException {
        if (path == null || !new File(path).exists()) {
            throw new IOException("Android dex 插件未初始化（assets 未解压）: " + path);
        }
        try {
            Class<?> dcl = Class.forName("dalvik.system.DexClassLoader");
            ClassLoader parent = DexlibRunner.class.getClassLoader();
            String optDir = (androidOptDir != null) ? androidOptDir
                    : new File(path).getParentFile().getAbsolutePath();
            return (ClassLoader) dcl.getConstructor(
                    String.class, String.class, String.class, ClassLoader.class)
                    .newInstance(path, optDir, null, parent);
        } catch (Throwable t) {
            throw new IOException("创建 DexClassLoader 失败(" + path + "): " + t, t);
        }
    }

    private static void invokeClass(ClassLoader cl, String fqcn, String[] args) throws IOException {
        try {
            Class<?> mainClass = Class.forName(fqcn, true, cl);
            Method m = mainClass.getMethod("main", String[].class);
            m.invoke(null, new Object[]{args});
        } catch (InvocationTargetException ite) {
            Throwable t = ite.getCause();
            throw new IOException(shortClassName(fqcn) + " 执行失败: "
                    + (t == null ? "未知" : t.toString()), t);
        } catch (Exception e) {
            throw new IOException("进程内调用 " + fqcn + " 失败: " + e, e);
        }
    }

    private static String shortClassName(String fqcn) {
        int i = fqcn.lastIndexOf('.');
        return i < 0 ? fqcn : fqcn.substring(i + 1);
    }

    /** 桌面：child-first URLClassLoader，先看 jar 内、后看 parent */
    private static ClassLoader childFirst(String jarPath) throws IOException {
        File jar = new File(jarPath);
        if (!jar.exists()) {
            throw new IOException("工具 jar 不存在: " + jar.getAbsolutePath());
        }
        try {
            return new ChildFirstJarClassLoader(
                    new URL[]{jar.toURI().toURL()}, DexlibRunner.class.getClassLoader());
        } catch (Exception e) {
            throw new IOException("创建 child-first 加载器失败: " + e, e);
        }
    }

    private static final class ChildFirstJarClassLoader extends URLClassLoader {
        ChildFirstJarClassLoader(URL[] urls, ClassLoader parent) {
            super(urls, parent);
        }

        @Override
        protected Class<?> loadClass(String name, boolean resolve) throws ClassNotFoundException {
            synchronized (this) {
                Class<?> c = findLoadedClass(name);
                if (c == null) {
                    boolean api = name.startsWith("java.")
                            || name.startsWith("javax.")
                            || name.startsWith("sun.")
                            || name.startsWith("jdk.")
                            || name.startsWith("android.");
                    if (api) {
                        c = super.loadClass(name, false);
                    } else {
                        try {
                            c = findClass(name);
                        } catch (ClassNotFoundException cnfe) {
                            c = super.loadClass(name, false);
                        }
                    }
                }
                if (resolve) {
                    resolveClass(c);
                }
                return c;
            }
        }
    }
}