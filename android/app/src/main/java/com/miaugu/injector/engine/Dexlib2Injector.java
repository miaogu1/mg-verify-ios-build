package com.miaugu.injector.engine;

import org.jf.dexlib2.DexFileFactory;
import org.jf.dexlib2.Opcodes;
import org.jf.dexlib2.builder.instruction.BuilderInstruction35c;
import org.jf.dexlib2.dexbacked.DexBackedDexFile;
import org.jf.dexlib2.iface.ClassDef;
import org.jf.dexlib2.iface.Method;
import org.jf.dexlib2.iface.MethodImplementation;
import org.jf.dexlib2.iface.MethodParameter;
import org.jf.dexlib2.iface.instruction.Instruction;
import org.jf.dexlib2.iface.instruction.ReferenceInstruction;
import org.jf.dexlib2.iface.reference.MethodReference;
import org.jf.dexlib2.immutable.ImmutableClassDef;
import org.jf.dexlib2.immutable.ImmutableDexFile;
import org.jf.dexlib2.immutable.ImmutableMethod;
import org.jf.dexlib2.immutable.ImmutableMethodImplementation;
import org.jf.dexlib2.immutable.reference.ImmutableMethodReference;
import org.jf.dexlib2.Opcode;

import java.io.File;
import java.io.IOException;
import java.util.ArrayList;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Set;

/**
 * 纯 dexlib2 进程内 Dex 注入器（单库、跨平台：JVM 与 Android 行为一致）。
 *
 * <p>在目标 APK 主 Activity 的 {@code onCreate} 开头插入一行
 * {@code invoke-static {p0}, Lload/tencent/lib/InjectActivator;->activate(Landroid/content/Context;)Z}，
 * 使 App 一启动即弹卡密验证窗。</p>
 *
 * <p>实现只用 immutable + builder 指令构造，读取写入全部由 dexlib2 完成；唯一的原生库依赖
 * 是 dexlib2(+guava)，可打进 App 的 classes.dex，进程内直接运行，不产生子进程、不依赖
 * java 命令、不依赖 DexClassLoader。</p>
 */
public final class Dexlib2Injector {

    private Dexlib2Injector() {
    }

    private static final String ACTIVATOR = "Lload/tencent/lib/InjectActivator;";
    private static final String ACTIVATE = "activate";
    private static final String CONTEXT = "Landroid/content/Context;";
    private static final String BOOLEAN = "Z";

    /**
     * @return true 注入成功；false 未找到主 Activity 或其 onCreate（可容忍跳过）
     */
    public static boolean inject(File dexFile, String mainActivity, String outputDex) throws IOException {
        if (mainActivity == null || mainActivity.trim().isEmpty()) {
            return false;
        }
        String desc = "L" + mainActivity.trim().replace('.', '/') + ";";
        Opcodes opcodes = Opcodes.getDefault();
        DexBackedDexFile dex = DexFileFactory.loadDexFile(dexFile, opcodes);

        List<ClassDef> out = new ArrayList<ClassDef>();
        boolean done = false;
        for (ClassDef cd : dex.getClasses()) {
            if (!done && cd.getType().equals(desc)) {
                ClassDef reinjected = rebuildWithCall(cd);
                if (reinjected == null) {
                    out.add(cd);
                } else {
                    out.add(reinjected);
                    done = true;
                }
            } else {
                out.add(cd);
            }
        }
        if (!done) {
            return false;
        }

        ImmutableDexFile ndf = new ImmutableDexFile(opcodes, out);
        DexFileFactory.writeDexFile(outputDex, ndf);
        return true;
    }

    /**
     * dexlib2 原生「触发注入 + 验证类合并」：把 verify dex 的类并入宿主 dex，
     * 使 InjectActivator 与主 Activity 处于同一 dex / 同一 classloader。
     * <p>不同于 {@link DexTriggerInjector} 的 baksmali+smali 文本重组——后者在部分方法
     * （如 hutool 的 AnnotationUtil.getRetentionPolicy）的 code_item 写入上会抛
     * smali 2.5.2 的 ExceptionWithContext，导致合并整包失败、被迫回退独立 dex；本方法用
     * dexlib2 自身的序列化器进程内直写，天然绕开该 bug，加固壳/iAPP 下也可靠。</p>
     *
     * @param hostDexPath   承载入口类的宿主 dex 临时文件
     * @param verifyDexBytes 要并入的验证 dex 字节
     * @param targetClasses 待注入入口（点分隔；首个为主 Activity）
     * @param outputDex     合并后 dex 输出路径
     * @return true 有入口被注入（首个入口必注入，否则抛异常）
     */
    public static boolean injectAndMerge(File hostDexPath, byte[] verifyDexBytes,
                                         List<String> targetClasses, String outputDex) throws IOException {
        Opcodes opcodes = Opcodes.getDefault();
        DexBackedDexFile host = DexFileFactory.loadDexFile(hostDexPath, opcodes);

        // 入口描述符（有序，首个为主 Activity，必选）
        List<String> descs = new ArrayList<String>(targetClasses.size());
        for (String c : targetClasses) {
            if (c != null && !c.trim().isEmpty()) {
                descs.add("L" + c.trim().replace('.', '/') + ";");
            }
        }
        if (descs.isEmpty()) {
            throw new IllegalStateException("未指定注入入口，无法做触发注入");
        }

        // 1) 对宿主每个入口类注入 activate（首个必选，缺失抛异常；其余尽力而为）
        List<ClassDef> out = new ArrayList<ClassDef>();
        boolean patched = false;
        for (ClassDef cd : host.getClasses()) {
            int idx = descs.indexOf(cd.getType());
            if (idx == 0) {
                ClassDef reinjected = rebuildWithCall(cd);
                if (reinjected == null) {
                    throw new IllegalStateException("主入口 " + targetClasses.get(0)
                            + " 无可注入的 onCreate/onResume");
                }
                out.add(reinjected);
                patched = true;
            } else if (idx > 0) {
                ClassDef reinjected = rebuildWithCall(cd);
                out.add(reinjected != null ? reinjected : cd);
            } else {
                out.add(cd);
            }
        }
        if (!patched) {
            throw new IllegalStateException("主入口不存在于宿主 dex: "
                    + targetClasses.get(0) + "（请核对目标主Activity）");
        }

        // 2) 并入验证类（同 dex 同 classloader）
        if (verifyDexBytes != null && verifyDexBytes.length > 0) {
            File vTmp = File.createTempFile("miaugu-verify", ".dex");
            try {
                java.nio.file.Files.write(vTmp.toPath(), verifyDexBytes);
                DexBackedDexFile v = DexFileFactory.loadDexFile(vTmp, opcodes);
                // ★ 去重：把本次注入的验证类视为唯一权威。若输入包已被注入过（宿主或
                //   其它 dex 里残留旧 InjectActivator 等验证类，含上一次应用的公钥配置），
                //   Android 解析同类时取到排在前面的旧类会导致公钥残留。这里先把宿主里
                //   与验证类同名的旧类全部剔除，只保留本次注入的（当前应用配置）单份。
                Set<String> verifyTypes = new LinkedHashSet<String>();
                for (ClassDef cd : v.getClasses()) {
                    verifyTypes.add(cd.getType());
                }
                List<ClassDef> hostOut = new ArrayList<ClassDef>(out.size());
                for (ClassDef cd : out) {
                    if (verifyTypes.contains(cd.getType())) {
                        continue; // 旧验证类直接丢弃，本轮验证类随后统一追加
                    }
                    hostOut.add(cd);
                }
                out.clear();
                out.addAll(hostOut);
                for (ClassDef cd : v.getClasses()) {
                    out.add(cd);
                }
            } finally {
                //noinspection ResultOfMethodCallIgnored
                vTmp.delete();
            }
        }

        // 3) 进程内直写（dexlib2 序列化器，绕开 smali code_item 写入 bug）
        ImmutableDexFile ndf = new ImmutableDexFile(opcodes, out);
        DexFileFactory.writeDexFile(outputDex, ndf);
        return true;
    }

    /** 重建主 Activity；若没有可注入的 onCreate/onResume 返回 null */
    private static ClassDef rebuildWithCall(ClassDef cd) {
        ImmutableMethodReference activate = new ImmutableMethodReference(
                ACTIVATOR, ACTIVATE,
                java.util.Collections.singletonList(CONTEXT),
                BOOLEAN);

        // 候选注入方法按生命周期优先级：onCreate/onResume 优先，其次 onStart/onPostCreate，
        // 最后回退 <init>（构造器，new 实例时必然执行，兜底含继承父类生命周期方法、本类未覆写的情形）。
        // activate() 幂等：验证成功后标记，之后不再重复弹窗，多入口触发只是 no-op，安全。
        // 必须分别遍历 direct 与 virtual，注入后的方法仍放回各自分组。
        // 否则把全部方法塞进 directMethods、virtual 留空会让 method_idx 与 ART 期望列表
        // 不一致（虚方法被列在 direct 区），启动时 dex 校验器直接拒绝整包 -> ClassNotFound 闪退。
        List<Method> dirOut = rebuildGroup(cd.getDirectMethods(), activate, true);
        List<Method> virOut = rebuildGroup(cd.getVirtualMethods(), activate, false);
        boolean anyPatched = containsPatched(dirOut, cd.getDirectMethods())
                || containsPatched(virOut, cd.getVirtualMethods());
        if (!anyPatched) {
            return null;
        }
        return new ImmutableClassDef(
                cd.getType(), cd.getAccessFlags(), cd.getSuperclass(),
                cd.getInterfaces(), cd.getSourceFile(), cd.getAnnotations(),
                cd.getStaticFields(), cd.getInstanceFields(),
                dirOut, virOut);
    }

    /** 判断重建后是否至少注入了一处（新旧方法实例引用不同即视为注入） */
    private static boolean containsPatched(List<Method> out, Iterable<? extends Method> orig) {
        for (Method m : out) {
            boolean seen = false;
            for (Method om : orig) {
                if (om == m) {
                    seen = true;
                    break;
                }
            }
            if (!seen) {
                return true;
            }
        }
        return false;
    }

    /**
     * 对一组方法做候选注入：命中候选方法且实现可用则前置 activate 调用；
     * 其余原样保留。返回注入后的方法组。inDirectOnly 仅用于日志区分（当前未用）。
     *
     * ★ 候选方法绝不允许包含 {@code <init>}（构造函数）！构造函数里 super() 之前的
     *   this 是 UninitializedThis，不能作为 Context 传给 activate，否则 ART 抛
     *   VerifyError 启动闪退。必须只在已初始化 this 的生命周期方法里注入。
     */
    private static List<Method> rebuildGroup(Iterable<? extends Method> src,
                                             ImmutableMethodReference activate,
                                             boolean inDirectOnly) {
        String[] candidates = {"onCreate", "onResume", "onStart", "onPostCreate"};
        List<Method> out = new ArrayList<Method>();
        for (Method m : src) {
            String mn = m.getName();
            boolean isCandidate = false;
            for (String c : candidates) {
                if (c.equals(mn)) {
                    isCandidate = true;
                    break;
                }
            }
            if (isCandidate
                    && m.getImplementation() != null
                    && m.getImplementation().getInstructions().iterator().hasNext()) {
                Method nm = prependCall(m, activate);
                if (nm != null) {
                    out.add(nm);
                    continue;
                }
            }
            out.add(m);
        }
        return out;
    }

    /** 在方法实现头部的 {@code invoke-super ...->onCreate(...)} 之后插入一条 activate 调用。
     *  找不到 super.onCreate 时退回方法头部插入（退化但仍有效）。 */
    private static Method prependCall(Method m, ImmutableMethodReference activate) {
        MethodImplementation impl = m.getImplementation();
        int regCount = impl.getRegisterCount();
        List<Instruction> orig = new ArrayList<Instruction>();
        for (Instruction in : impl.getInstructions()) {
            orig.add(in);
        }
        int insertAt = orig.size();
        boolean isStatic = (m.getAccessFlags() & 0x8) != 0; // ACC_STATIC
        if (!isStatic) {
            for (int i = 0; i < orig.size(); i++) {
                Instruction ins = orig.get(i);
                if (ins.getOpcode() == Opcode.INVOKE_SUPER
                        && ins instanceof ReferenceInstruction) {
                    ReferenceInstruction ri = (ReferenceInstruction) ins;
                    if (ri.getReference() instanceof MethodReference) {
                        MethodReference mr = (MethodReference) ri.getReference();
                        if (mr.getName().equals("onCreate")) {
                            insertAt = i + 1; // super.onCreate 之后那一行
                            break;
                        }
                    }
                }
            }
        }

        // 传给 activate(Context)：优先用 this（Activity 本身即 Context），寄存区布局
        // 参数在最前（含隐式 this），故 thisReg = regCount - 1 - 显式参数字数。
        int paramWords = 0;
        if (!isStatic) {
            for (MethodParameter p : m.getParameters()) {
                String t = p.getType();
                paramWords += ("J".equals(t) || "D".equals(t)) ? 2 : 1;
            }
            if (insertAt >= orig.size() && !orig.isEmpty()) {
                insertAt = 0;
            }
        }
        int thisReg = isStatic ? 0 : regCount - 1 - paramWords;
        if (thisReg < 0) {
            thisReg = 0;
        }

        List<Instruction> insns = new ArrayList<Instruction>(orig.size() + 4);
        for (Instruction i : orig) {
            insns.add(i);
        }
        insns.add(insertAt,
                new BuilderInstruction35c(Opcode.INVOKE_STATIC, 1, thisReg, 0, 0, 0, 0, activate));

        MethodImplementation newImpl;
        try {
            newImpl = new ImmutableMethodImplementation(
                    regCount, insns, impl.getTryBlocks(), impl.getDebugItems());
        } catch (Throwable t) {
            return null;
        }
        return new ImmutableMethod(
                m.getDefiningClass(), m.getName(), m.getParameters(), m.getReturnType(),
                m.getAccessFlags(), m.getAnnotations(),
                m.getHiddenApiRestrictions(), newImpl);
    }
}