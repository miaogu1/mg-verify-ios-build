package com.miaugu.injector.engine;

import com.miaugu.injector.engine.Axml.Attr;
import com.miaugu.injector.engine.Axml.Node;

import java.io.File;
import java.io.FileOutputStream;
import java.nio.file.Files;

/**
 * AXML 模块的单元测试思路入口（可在桌面以 java 直接运行，验证解析/改写/回写闭环）。
 *
 * <p>用法：</p>
 * <pre>
 *   java -cp &lt;classes&gt; com.miaugu.injector.engine.TestMain dump &lt;AndroidManifest.xml&gt;
 *   java -cp &lt;classes&gt; com.miaugu.injector.engine.TestMain inject &lt;in-manifest&gt; &lt;out-manifest&gt; [pkg]
 * </pre>
 *
 * <p>回归断言思路：</p>
 * <ul>
 *   <li>roundtrip：解析 -> 直接回写 -> 再解析，字符串池集合应一致、节点数一致。</li>
 *   <li>重打包后由 aapt2 link / apksigner verify / aapt dump xmltree 对产物做合法校验。</li>
 *   <li>注入后应能解析出 {@code uses-permission}、{@code provider}、{@code service} 三类新节点。</li>
 * </ul>
 */
public final class TestMain {

    private TestMain() {
    }

    public static void main(String[] args) throws Exception {
        if (args.length < 2) {
            System.out.println("usage:");
            System.out.println("  dump <in.xml>");
            System.out.println("  inject <in.xml> <out.xml> [pkgSuffix]");
            System.out.println("  patchlegacy <in.xml> <out.xml>     # 给 <application> 加 requestLegacyExternalStorage");
            return;
        }
        String mode = args[0];
        byte[] data = Files.readAllBytes(new File(args[1]).toPath());

        if ("patchlegacy".equals(mode)) {
            Axml ax = Axml.parse(data, 0, data.length);
            addRequestLegacyExternalStorage(ax);
            byte[] out = AxmlWriter.write(ax);
            FileOutputStream fos = new FileOutputStream(args[2]);
            fos.write(out);
            fos.close();
            System.out.println("patched requestLegacyExternalStorage -> " + args[2]
                    + " bytes=" + out.length);
            return;
        }
        if ("dump".equals(mode)) {
            Axml ax = Axml.parse(data, 0, data.length);
            dump(ax);
        } else if ("inject".equals(mode)) {
            Axml ax = Axml.parse(data, 0, data.length);
            for (int i = 0; i < ax.strings.size(); i++) {
                System.out.println("[" + i + "] " + ax.strings.get(i));
            }
            Config cfg = new Config();
            if (args.length >= 4) {
                cfg.authoritySuffix = args[3];
            }
            ManifestInjector mi = new ManifestInjector(ax);
            byte[] out = mi.injectAndWrite(cfg);
            FileOutputStream fos = new FileOutputStream(args[2]);
            fos.write(out);
            fos.close();
            System.out.println("injected -> " + args[2] + " bytes=" + out.length
                    + " package=" + mi.packageName + " mainActivity=" + mi.mainActivity
                    + " authority=" + cfg.providerAuthority);
        } else {
            System.out.println("unknown mode: " + mode);
        }
    }

    private static void dump(Axml ax) {
        System.out.println("== strings (n=" + ax.strings.size() + ", utf8=" + ax.poolUtf8 + ") ==");
        for (int i = 0; i < ax.strings.size(); i++) {
            System.out.println("  [" + i + "] " + ax.strings.get(i));
        }
        System.out.println("== resourceMap ==");
        for (Integer k : ax.resourceMap.keySet()) {
            System.out.println("  str[" + k + "] -> 0x" + Integer.toHexString(ax.resourceMap.get(k)));
        }
        System.out.println("== nodes (n=" + ax.nodes.size() + ") ==");
        for (Node n : ax.nodes) {
            switch (n.type) {
                case Axml.NODE_START_NS:
                    System.out.println("  <ns " + ax.str(n.prefix) + "=" + ax.str(n.uri) + ">");
                    break;
                case Axml.NODE_END_NS:
                    System.out.println("  </ns " + ax.str(n.prefix) + ">");
                    break;
                case Axml.NODE_START_TAG:
                    StringBuilder sb = new StringBuilder();
                    sb.append("  <").append(ax.str(n.name));
                    if (n.attrs != null) {
                        for (Attr a : n.attrs) {
                            sb.append(" ").append(str(ax, a.ns)).append(':').append(ax.str(a.name)).append('=');
                            if (a.isString()) {
                                sb.append('"').append(ax.str((int) a.valueData)).append('"');
                            } else {
                                sb.append('#').append(Integer.toHexString((int) a.valueData));
                            }
                        }
                    }
                    sb.append(">");
                    System.out.println(sb);
                    break;
                case Axml.NODE_END_TAG:
                    System.out.println("  </" + ax.str(n.name) + ">");
                    break;
                default:
                    break;
            }
        }
    }

    private static String str(Axml ax, int idx) {
        String s = ax.str(idx);
        return s == null ? "?ns?" : s;
    }

    /**
     * 给 <application> 补 android:requestLegacyExternalStorage=true（布尔，资源id 0x01010594）。
     * 该属性属于 API 29 框架属性，用 API 28 的 android.jar 编译时 aapt2 会在 link 阶段报错，
     * 故在 link 之后由本工具直接写进二进制清单。已存在则跳过。
     */
    private static void addRequestLegacyExternalStorage(Axml ax) {
        String NS_ANDROID = "http://schemas.android.com/apk/res/android";
        int androidNs = ax.intern(NS_ANDROID);
        int nameIdx = ax.intern("requestLegacyExternalStorage");
        // 该属性名在资源映射(ResourceMap)中的 android 资源id（框架常量）
        Integer rid = ax.resourceMap.get(nameIdx);
        if (rid == null || rid == 0) {
            ax.resourceMap.put(nameIdx, 0x01010594);
        }
        int appIdx = -1;
        for (int i = 0; i < ax.nodes.size(); i++) {
            Axml.Node n = ax.nodes.get(i);
            if (n.type == Axml.NODE_START_TAG && "application".equals(ax.str(n.name))) {
                appIdx = i;
                break;
            }
        }
        if (appIdx < 0) {
            throw new IllegalStateException("未找到 <application> 节点");
        }
        Axml.Node app = ax.nodes.get(appIdx);
        // 已存在则跳过
        for (Attr a : app.attrs) {
            if (a.ns == androidNs && nameIdx == a.name) {
                return;
            }
        }
        Attr a = new Attr();
        a.ns = androidNs;
        a.name = nameIdx;
        a.rawValue = -1;
        a.valueType = 0x12; // TYPE_INT_BOOLEAN
        a.valueData = 1;    // true
        app.attrs.add(a);
    }
}