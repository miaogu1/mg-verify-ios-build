package com.miaugu.injector.engine;

import org.jf.dexlib2.DexFileFactory;
import org.jf.dexlib2.Opcodes;
import org.jf.dexlib2.dexbacked.DexBackedDexFile;
import org.jf.dexlib2.iface.ClassDef;
import org.jf.dexlib2.iface.Field;
import org.jf.dexlib2.iface.Method;
import org.jf.dexlib2.iface.instruction.ReferenceInstruction;
import org.jf.dexlib2.iface.reference.FieldReference;
import org.jf.dexlib2.iface.reference.MethodReference;
import org.jf.dexlib2.iface.reference.Reference;
import org.jf.dexlib2.iface.reference.TypeReference;
import org.jf.dexlib2.immutable.ImmutableClassDef;
import org.jf.dexlib2.immutable.ImmutableDexFile;

import java.io.File;
import java.io.IOException;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * 方法数超限场景的「主 dex 优先重划分 + 验证类并入」。
 *
 * <p>当目标 App 主 dex 方法数接近/超 65535 上限、无法直接并入验证类时，本类把产于：
 * <ol>
 *   <li>读主 dex 全部分类与验证 dex 分类；</li>
 *   <li>从入口类（Application/主入口/Provider/VerifyActivity）出发做类型引用闭包，
 *       得到「启动路径必须留在主 dex 的核类别集」（含验证类）；</li>
 *   <li>把主 dex 里【不在核集】的冷类别偏心迁出到新 secondary dex（对 ART 跨 dex 无害），
 *       直到主 dex（核心 + 验证类）各项索引（type/method/field/proto）都低于安全上限；</li>
 *   <li>验证类并入主 dex，与 Application 同 dex 同 classloader，避免跨 dex 闪退。</li>
 * </ol></p>
 *
 * <p>说明：只迁「启动路径之外」的类别，启动必用类一律保留在主 dex，故不会引入
 * 早期初始化解析不到的问题；迁出的冷类别被其它主 dex 类别引用跨 dex，ART 可解析。</p>
 */
public final class RepartitionMerge {

    private RepartitionMerge() {
    }

    /** 单条 dex 各项索引安全上限（65536 为硬限，留头部余量） */
    private static final int SAFE_METHODS = 60000;
    private static final int SAFE_TYPES = 60000;
    private static final int SAFE_FIELDS = 60000;
    private static final int SAFE_PROTOS = 60000;

    /** 迁移候选时单条 secondary dex 的方法数软上限（分片用） */
    private static final int SLICE_METHODS = 45000;

    /** 结果：新的主 dex 字节 + 迁出的 secondary dex 字节列表（可能为空） */
    public static final class Result {
        public final byte[] primary;
        public final List<byte[]> secondary = new ArrayList<byte[]>();

        public Result(byte[] primary) {
            this.primary = primary;
        }

        public boolean hasOverflow() {
            return !secondary.isEmpty();
        }
    }

    /**
     * 尝试重划分合并。
     *
     * @param hostDex  主 classes.dex 字节（含 Application 类）
     * @param verifyDex 验证 dex 字节
     * @param coreTypes 必须留在主 dex 的入口类描述符（点分隔，如 "com.androlua.LuaApplication"）
     * @return 合并后的主 dex 与迁出 secondary；任何不可行/异常返回 null（调用方回退）
     */
    public static Result tryMerge(byte[] hostDex, byte[] verifyDex, List<String> coreTypes) {
        return tryMergeWithBudget(hostDex, verifyDex, coreTypes, SAFE_METHODS, SLICE_METHODS);
    }

    /**
     * 可注入方法预算的重划分（含测试用：把预算压小可强制触发"冷类别迁出 + 分片"）。
     */
    static Result tryMergeWithBudget(byte[] hostDex, byte[] verifyDex, List<String> coreTypes,
                                     int safeMethods, int sliceMethods) {
        if (hostDex == null || verifyDex == null || coreTypes == null || coreTypes.isEmpty()) {
            return null;
        }
        File dir = null;
        try {
            dir = java.nio.file.Files.createTempDirectory("miaugu-repart").toFile();
            File hf = new File(dir, "host.dex");
            File vf = new File(dir, "verify.dex");
            java.nio.file.Files.write(hf.toPath(), hostDex);
            java.nio.file.Files.write(vf.toPath(), verifyDex);
            Opcodes op = Opcodes.getDefault();
            DexBackedDexFile host = DexFileFactory.loadDexFile(hf, op);
            DexBackedDexFile verify = DexFileFactory.loadDexFile(vf, op);

            // 主 dex 现有全部分类：type -> ClassDef
            Map<String, ClassDef> hostClasses = new HashMap<String, ClassDef>();
            for (ClassDef cd : host.getClasses()) {
                hostClasses.put(cd.getType(), cd);
            }

            // 启动核集：从入口类出发的引用闭包 ∩ 主 dex 类别 + 验证类
            Set<String> core = new LinkedHashSet<String>();
            for (String c : coreTypes) {
                String d = "L" + c.trim().replace('.', '/') + ";";
                if (hostClasses.containsKey(d)) {
                    gatherClosure(d, hostClasses, core);
                }
            }
            for (ClassDef cd : verify.getClasses()) {
                core.add(cd.getType());
            }

            // 主 dex 中被迁出的冷类别 = 全类别 - 核集
            List<ClassDef> keep = new ArrayList<ClassDef>(core.size());
            List<ClassDef> evict = new ArrayList<ClassDef>();
            for (ClassDef cd : host.getClasses()) {
                if (core.contains(cd.getType())) {
                    keep.add(cd);
                } else {
                    evict.add(cd);
                }
            }
            // 追加验证类到保留列表
            for (ClassDef cd : verify.getClasses()) {
                keep.add(cd);
            }

            // 写新主 dex（dexlib2 会自动重排索引）；核集通常远低于 65535，无需再切片。
            byte[] primary = writeDex(op, keep, dir, "primary.dex");
            if (primary == null || !indexesSafe(primary, safeMethods)) {
                return null;
            }

            Result res = new Result(primary);
            if (!evict.isEmpty()) {
                // 冷类别写后回读、自适应对半拆分成一条或多条合法 secondary dex：
                // 先整片写，若超安全上限/写入失败则对半再切，保证每条真实合法（不回退坏包）。
                List<byte[]> chunks = new ArrayList<byte[]>();
                if (!sliceAdaptive(op, evict, safeMethods, dir, chunks)) {
                    return null;
                }
                for (byte[] sd : chunks) {
                    res.secondary.add(sd);
                }
            }
            return res;
        } catch (Throwable t) {
            return null;
        } finally {
            if (dir != null) {
                deleteTree(dir);
            }
        }
    }

    /** 从某类出发做类型引用闭包（仅收录主 dex 中存在的类） */
    private static void gatherClosure(String type, Map<String, ClassDef> hostClasses,
                                      Set<String> core) {
        if (core.contains(type) || !hostClasses.containsKey(type)) {
            return;
        }
        core.add(type);
        ClassDef cd = hostClasses.get(type);
        // 父类 / 接口 / 注解
        if (cd.getSuperclass() != null && hostClasses.containsKey(cd.getSuperclass())) {
            gatherClosure(cd.getSuperclass(), hostClasses, core);
        }
        for (String itf : cd.getInterfaces()) {
            if (hostClasses.containsKey(itf)) {
                gatherClosure(itf, hostClasses, core);
            }
        }
        for (Field f : cd.getFields()) {
            String ft = f.getType();
            if (ft != null && hostClasses.containsKey(ft)) {
                gatherClosure(ft, hostClasses, core);
            }
        }
        // 方法字节码中引用的类型
        for (Method m : cd.getMethods()) {
            String rt = m.getReturnType();
            if (rt != null && hostClasses.containsKey(rt)) {
                gatherClosure(rt, hostClasses, core);
            }
            for (org.jf.dexlib2.iface.MethodParameter p : m.getParameters()) {
                if (hostClasses.containsKey(p.getType())) {
                    gatherClosure(p.getType(), hostClasses, core);
                }
            }
            org.jf.dexlib2.iface.MethodImplementation impl = m.getImplementation();
            if (impl == null) {
                continue;
            }
            for (org.jf.dexlib2.iface.instruction.Instruction ins : impl.getInstructions()) {
                if (!(ins instanceof ReferenceInstruction)) {
                    continue;
                }
                Reference r = ((ReferenceInstruction) ins).getReference();
                String targetType = null;
                if (r instanceof MethodReference) {
                    targetType = ((MethodReference) r).getDefiningClass();
                } else if (r instanceof FieldReference) {
                    targetType = ((FieldReference) r).getDefiningClass();
                } else if (r instanceof TypeReference) {
                    targetType = ((TypeReference) r).getType();
                }
                if (targetType != null && hostClasses.containsKey(targetType)
                        && !core.contains(targetType) && !targetType.equals(type)) {
                    gatherClosure(targetType, hostClasses, core);
                }
            }
        }
    }

    /** 写后回读、自适应对半拆分，保证每条 secondary dex 真实合法 */
    private static boolean sliceAdaptive(Opcodes op, List<ClassDef> cls, int safeMethods,
                                         File dir, List<byte[]> out) {
        byte[] b = writeDex(op, cls, dir, "secondary.dex");
        if (b != null && indexesSafe(b, safeMethods)) {
            out.add(b);
            return true;
        }
        if (cls.size() <= 1) {
            return false;
        }
        int mid = cls.size() / 2;
        List<ClassDef> left = new ArrayList<ClassDef>(cls.subList(0, mid));
        List<ClassDef> right = new ArrayList<ClassDef>(cls.subList(mid, cls.size()));
        return sliceAdaptive(op, left, safeMethods, dir, out)
                && sliceAdaptive(op, right, safeMethods, dir, out);
    }

    /** 用不可变构造写一份 dex 到字节 */
    private static byte[] writeDex(Opcodes op, List<ClassDef> classes, File dir, String name) {
        String out = new File(dir, name).getAbsolutePath();
        try {
            List<ImmutableClassDef> ims = new ArrayList<ImmutableClassDef>(classes.size());
            for (ClassDef cd : classes) {
                ims.add(ImmutableClassDef.of(cd));
            }
            ImmutableDexFile dex = new ImmutableDexFile(op, ims);
            DexFileFactory.writeDexFile(out, dex);
            return java.nio.file.Files.readAllBytes(new File(out).toPath());
        } catch (Throwable t) {
            return null;
        }
    }

    /** 校验 dex 各项索引表大小低于安全上限 */
    private static boolean indexesSafe(byte[] dex, int safeMethods) {
        int m = safeMethods > 0 ? safeMethods : SAFE_METHODS;
        return u4(dex, 0x3C) < SAFE_TYPES
                && u4(dex, 0x54) < m
                && u4(dex, 0x4C) < SAFE_FIELDS
                && u4(dex, 0x44) < SAFE_PROTOS;
    }

    private static long u4(byte[] b, int off) {
        if (off + 4 > b.length) {
            return 0;
        }
        return (b[off] & 0xFFL)
                | ((b[off + 1] & 0xFFL) << 8)
                | ((b[off + 2] & 0xFFL) << 16)
                | ((b[off + 3] & 0xFFL) << 24);
    }

    private static void deleteTree(File f) {
        if (f == null) {
            return;
        }
        File[] ch = f.listFiles();
        if (ch != null) {
            for (File c : ch) {
                deleteTree(c);
            }
        }
        //noinspection ResultOfMethodCallIgnored
        f.delete();
    }
}