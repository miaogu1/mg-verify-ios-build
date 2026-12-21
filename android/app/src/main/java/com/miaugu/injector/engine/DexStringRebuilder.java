package com.miaugu.injector.engine;

import java.io.File;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.List;
import java.util.Map;

/**
 * 用 baksmali + smali 重建 verify dex 的方式替换字符串常量。
 *
 * <p>相比 {@link DexConfigPatch#patchStrings} 的"原地覆写"（新串编码长度必须 ≤ 旧串，否则
 * 放不进旧块被静默跳过），本方案对任意长度的新字符串都有效：反汇编 -> 替换 smali 里的字符串
 * 字面量 -> 重汇编。同时支持把旧域名在字符串字面量内做子串替换（如把 SDK 里所有
 * {@code https://yz.blyfw.cn/api/...} 完整 URL 一并换成新域名），保证改服务器后所有请求
 * 地址都指向新主机。</p>
 *
 * <p>工具通过 {@link DexTriggerInjector.Runner} 运行（桌面走 child-first URLClassLoader
 * 进程内调用 smali/baksmali jar，Android 走 assets 里的 smali.dex/baksmali.dex 插件），
 * 与目标 dex 触发注入共用同一套工具链。</p>
 */
public final class DexStringRebuilder {

    private DexStringRebuilder() {
    }

    /**
     * 重建 dex 并替换字符串与整数常量。
     *
     * @param dex         verify dex 字节
     * @param exactMap    精确替换：旧字符串 -> 新字符串（如 APP_KEY、服务器公钥占位串）
     * @param hostOld     旧域名（如 "yz.blyfw.cn"），在字符串字面量内做子串替换；为空则跳过
     * @param hostNew     新域名；为空则跳过域名替换
     * @param intMap      静态 int 字段名 -> 新值（改写 InjectActivator 的 &lt;clinit&gt; const 指令）
     * @param baksmaliJar baksmali.jar 路径
     * @param smaliJar    smali.jar 路径
     * @param runner      工具运行器
     * @param workDir     临时工作目录（可空，自动创建）
     * @return 重建后的 dex 字节
     */
    public static byte[] rebuild(byte[] dex, Map<String, String> exactMap,
                                 String hostOld, String hostNew,
                                 Map<String, Integer> intMap,
                                 String baksmaliJar, String smaliJar,
                                 DexTriggerInjector.Runner runner, File workDir) throws IOException {
        if (dex == null || dex.length == 0) {
            return dex;
        }
        if (runner == null) {
            runner = new DexTriggerInjector.JavaJarRunner();
        }
        if (workDir == null) {
            workDir = Files.createTempDirectory("miaugu-str").toFile();
        }
        Path dexFile = new File(workDir, "verify.dex").toPath();
        Path smaliDir = new File(workDir, "smali").toPath();
        Path newDex = new File(workDir, "verify-patched.dex").toPath();

        Files.write(dexFile, dex);
        if (smaliDir.toFile().exists()) {
            deleteRecursive(smaliDir.toFile());
        }
        runner.run(args("d", baksmaliJar, dexFile.toString(), "-o", smaliDir.toString()));
        replaceInSmali(smaliDir.toFile(), exactMap, hostOld, hostNew);
        if (intMap != null && !intMap.isEmpty()) {
            replaceClinitInts(smaliDir.toFile(), intMap);
        }
        if (newDex.toFile().exists()) {
            //noinspection ResultOfMethodCallIgnored
            newDex.toFile().delete();
        }
        runner.run(args("a", smaliJar, smaliDir.toString(), "-o", newDex.toString()));
        return Files.readAllBytes(newDex);
    }

    /* ---------------- 字符串替换 ---------------- */

    private static void replaceInSmali(File dir, Map<String, String> exactMap,
                                       String hostOld, String hostNew) throws IOException {
        // 精确替换按旧串长度降序，保证更具体的串先替换
        List<Map.Entry<String, String>> exact = new ArrayList<Map.Entry<String, String>>();
        if (exactMap != null) {
            exact.addAll(exactMap.entrySet());
            exact.sort(new Comparator<Map.Entry<String, String>>() {
                @Override
                public int compare(Map.Entry<String, String> a, Map.Entry<String, String> b) {
                    return Integer.compare(b.getKey().length(), a.getKey().length());
                }
            });
        }
        File[] files = dir.listFiles();
        if (files == null) {
            return;
        }
        for (File f : files) {
            if (f.isDirectory()) {
                replaceInSmali(f, exactMap, hostOld, hostNew);
            } else if (f.getName().endsWith(".smali")) {
                replaceInFile(f, exact, hostOld, hostNew);
            }
        }
    }

    private static void replaceInFile(File f, List<Map.Entry<String, String>> exact,
                                      String hostOld, String hostNew) throws IOException {
        List<String> lines = Files.readAllLines(f.toPath(), StandardCharsets.UTF_8);
        boolean changed = false;
        List<String> out = new ArrayList<String>(lines.size());
        for (String line : lines) {
            String nl = line;
            // 1) 域名子串替换（仅作用于字符串字面量内）
            if (hostOld != null && !hostOld.isEmpty()
                    && hostNew != null && !hostNew.isEmpty()
                    && nl.contains("\"")) {
                String after = replaceHostInLiterals(nl, hostOld, hostNew);
                if (!after.equals(nl)) {
                    nl = after;
                    changed = true;
                }
            }
            // 2) 精确替换（带引号匹配整个字面量）
            for (Map.Entry<String, String> e : exact) {
                String oldLit = "\"" + smaliEscape(e.getKey()) + "\"";
                String newLit = "\"" + smaliEscape(e.getValue()) + "\"";
                if (nl.contains(oldLit)) {
                    nl = nl.replace(oldLit, newLit);
                    changed = true;
                }
            }
            out.add(nl);
        }
        if (changed) {
            Files.write(f.toPath(), out, StandardCharsets.UTF_8);
        }
    }

    /** 在字符串字面量（"..."）内把 oldHost 替换为 newHost；字符字面量（'...'）原样保留 */
    private static String replaceHostInLiterals(String line, String oldHost, String newHost) {
        StringBuilder sb = new StringBuilder(line.length() + 16);
        int i = 0;
        int n = line.length();
        while (i < n) {
            char c = line.charAt(i);
            if (c == '"') {
                // 字符串字面量：找到结束引号（跳过反斜杠转义），内部做域名替换
                int j = i + 1;
                while (j < n) {
                    char cj = line.charAt(j);
                    if (cj == '\\') {
                        j += 2;
                        continue;
                    }
                    if (cj == '"') {
                        break;
                    }
                    j++;
                }
                if (j >= n) {
                    j = n - 1; // 未闭合，保守处理
                }
                String content = line.substring(i + 1, j);
                String newContent = content.replace(oldHost, smaliEscape(newHost));
                sb.append('"').append(newContent).append('"');
                i = j + 1;
            } else if (c == '\'') {
                // 字符字面量（如 '\''、'\"'）：原样复制，不做替换
                int j = i + 1;
                while (j < n) {
                    char cj = line.charAt(j);
                    if (cj == '\\') {
                        j += 2;
                        continue;
                    }
                    if (cj == '\'') {
                        break;
                    }
                    j++;
                }
                if (j >= n) {
                    j = n - 1;
                }
                sb.append(line, i, j + 1);
                i = j + 1;
            } else {
                sb.append(c);
                i++;
            }
        }
        return sb.toString();
    }

    /** smali 字符串字面量转义（与 Java 风格一致） */
    static String smaliEscape(String s) {
        StringBuilder sb = new StringBuilder(s.length() + 8);
        for (int i = 0; i < s.length(); i++) {
            char c = s.charAt(i);
            switch (c) {
                case '\\':
                    sb.append("\\\\");
                    break;
                case '"':
                    sb.append("\\\"");
                    break;
                case '\n':
                    sb.append("\\n");
                    break;
                case '\r':
                    sb.append("\\r");
                    break;
                case '\t':
                    sb.append("\\t");
                    break;
                case '\b':
                    sb.append("\\b");
                    break;
                case '\f':
                    sb.append("\\f");
                    break;
                default:
                    if (c < 0x20 || c > 0x7e) {
                        sb.append(String.format("\\u%04x", (int) c));
                    } else {
                        sb.append(c);
                    }
            }
        }
        return sb.toString();
    }

    /* ---------------- 整数常量替换 ---------------- */

    /** 匹配 const/const4/const16/const-high16 指令：{const/4|const/16|const|const/high16} {vN}, {值} */
    private static final java.util.regex.Pattern CONST_INSN =
            java.util.regex.Pattern.compile(
                    "^(const(?:/4|/16|/high16)?)\\s+(v\\d+),\\s+(-?0x[0-9a-fA-F]+|-?\\d+)");

    /** 匹配 sput 指令（仅 int 字段，类型后缀 :I）：sput {vN}, Lload/tencent/lib/InjectActivator;->{字段}:I */
    private static final java.util.regex.Pattern SPUT_INSN =
            java.util.regex.Pattern.compile(
                    "^sput\\s+(v\\d+),\\s+Lload/tencent/lib/InjectActivator;->(\\w+):I");

    /**
     * 改写 InjectActivator 的 &lt;clinit&gt; 里静态 int 字段的 const 立即数。
     * 原理：在 smali 文本层找到"const vX, 旧值"与"sput vX, 字段"的指令对，把 const 的立即数
     * 换成新值。若新值超出原指令格式（如 const/16 放不下 99999），自动升级为 const（31i），
     * 由 smali 重新编码，避免手工改字节时指令长度变化导致的偏移错乱。
     */
    private static void replaceClinitInts(File dir, Map<String, Integer> intMap) throws IOException {
        File f = new File(dir, "load/tencent/lib/InjectActivator.smali");
        if (!f.exists()) {
            return;
        }
        List<String> lines = Files.readAllLines(f.toPath(), StandardCharsets.UTF_8);
        boolean inClinit = false;
        int[] lastConstLine = new int[256]; // 寄存器 -> 最近一次 const 指令所在行号
        java.util.Arrays.fill(lastConstLine, -1);
        boolean changed = false;
        for (int i = 0; i < lines.size(); i++) {
            String t = lines.get(i).trim();
            if (t.startsWith(".method") && t.contains("<clinit>")) {
                inClinit = true;
                continue;
            }
            if (inClinit && t.startsWith(".end method")) {
                break;
            }
            if (!inClinit) {
                continue;
            }
            java.util.regex.Matcher cm = CONST_INSN.matcher(t);
            if (cm.matches()) {
                int reg = Integer.parseInt(cm.group(2).substring(1));
                lastConstLine[reg] = i;
                continue;
            }
            java.util.regex.Matcher sm = SPUT_INSN.matcher(t);
            if (sm.matches()) {
                int reg = Integer.parseInt(sm.group(1).substring(1));
                String field = sm.group(2);
                Integer newVal = intMap.get(field);
                if (newVal == null) {
                    continue;
                }
                int constLine = lastConstLine[reg];
                if (constLine < 0) {
                    continue;
                }
                lines.set(constLine, rewriteConstLine(lines.get(constLine), reg, newVal));
                changed = true;
            }
        }
        if (changed) {
            Files.write(f.toPath(), lines, StandardCharsets.UTF_8);
        }
    }

    /** 按新值选择最紧凑且能容纳的 const 指令格式，重写该行（保留原缩进） */
    private static String rewriteConstLine(String origLine, int reg, int value) {
        int idx = origLine.indexOf("const");
        String indent = idx > 0 ? origLine.substring(0, idx) : "    ";
        String regStr = "v" + reg;
        if (value >= -8 && value <= 7) {
            return indent + "const/4 " + regStr + ", " + value;
        } else if (value >= Short.MIN_VALUE && value <= Short.MAX_VALUE) {
            return indent + "const/16 " + regStr + ", " + value;
        } else {
            return indent + "const " + regStr + ", " + value;
        }
    }

    /* ---------------- 工具 ---------------- */

    /** 组装 Runner 参数：{jar, mode, rest...} */
    private static List<String> args(String mode, String jar, String... rest) {
        List<String> l = new ArrayList<String>(2 + rest.length);
        l.add(jar);
        l.add(mode);
        for (String s : rest) {
            l.add(s);
        }
        return l;
    }

    private static void deleteRecursive(File f) throws IOException {
        if (!f.exists()) {
            return;
        }
        if (f.isDirectory()) {
            File[] children = f.listFiles();
            if (children != null) {
                for (File c : children) {
                    deleteRecursive(c);
                }
            }
        }
        //noinspection ResultOfMethodCallIgnored
        f.delete();
    }
}
