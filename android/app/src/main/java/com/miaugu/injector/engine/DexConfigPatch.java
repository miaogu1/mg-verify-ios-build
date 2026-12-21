package com.miaugu.injector.engine;

import java.util.Map;

/**
 * 尽力而为的 Dex 配置字符串打补丁（写入 verify dex 前调用）。
 *
 * <p>原理：DEX 的 string_data_item 采用 MUTF-8 定长编码（uleb128 长度 + 字节 + 0x00 结束）。
 * 若新字符串的编码长度 ≤ 旧字符串的编码长度，就可在原偏移处原地覆写并空填，既不改变
 * 字符串索引、也不移动后续数据，安全性高。</p>
 *
 * <p>注意：这只是"字符串常量"级别的补丁，用于注入器界面里改 appKey / 服务器域名等字符串配置。
 * 整数配置（appId/noticeId/shopId/heartTime）在 SDK 源码里以 {@code const} 指令编译进 dex，
 * 属于编译期常量，需在 SDK 源码侧重新打包 verify dex；因此本类只处理字符串，且仅在
 * {@link Config#patchDexConfig}=true 时尝试。任何失败都会被上层吞掉，不影响注入主流程。</p>
 */
public final class DexConfigPatch {

    private DexConfigPatch() {
    }

    /**
     * @param dex        verify_classes2.dex 内容
     * @param oldToNew   旧字符串 -> 新字符串
     * @return 打补丁后的 dex（失败/无需改写时可能返回同一数组的副本）
     */
    public static byte[] patchStrings(byte[] dex, Map<String, String> oldToNew) {
        if (dex == null || dex.length < 0x3C || oldToNew == null || oldToNew.isEmpty()) {
            return dex;
        }
        byte[] out = dex.clone();
        int dexSize = (int) readU32(out, 32); // header.file_size
        int stringIdsSize = (int) readU32(out, 56); // header.string_ids_size
        int stringIdsOff = (int) readU32(out, 60);  // header.string_ids_off
        if (stringIdsOff + stringIdsSize * 4L > dexSize) {
            return dex;
        }
        for (int i = 0; i < stringIdsSize; i++) {
            int dataOff = (int) readU32(out, stringIdsOff + i * 4);
            if (dataOff <= 0 || dataOff >= dexSize) {
                continue;
            }
            DexString ds = readStringAt(out, dataOff, dexSize);
            if (ds == null) {
                continue;
            }
            String replacement = oldToNew.get(ds.value);
            if (replacement == null) {
                continue;
            }
            byte[] oldBytes = ds.mutf8;
            byte[] newBytes = encodeMutf8(replacement);
            byte[] lenBuf = encodeUleb(replacement.length());
            int newBlockLen = lenBuf.length + newBytes.length + 1;
            if (newBlockLen > ds.blockLen) {
                continue; // 新串编码后放不进旧块，跳过（可用性由外部保证）
            }
            // 原地覆写：uleb(utf16len) + bytes + 0
            int p = dataOff;
            for (byte b : lenBuf) {
                out[p++] = b;
            }
            for (byte b : newBytes) {
                out[p++] = b;
            }
            out[p] = 0;
        }
        // ★ 真机"注入后损坏"修复：改完字符串必须先重算 dex header 的 checksum 与 signature。
        //   否则 dex 内容与 header 不一致，Android 加载该 dex 报"应用已损坏/Corrupt dex"。
        out = recomputeHeader(out);
        return out;
    }

    /**
     * 打补丁静态 int 字段的初始值（DEX class_def.static_values 里的 encoded_array）。
     * 用于把 APP_ID/NOTICE_ID/SHOP_ID/HEART_TIME 等整数配置直接写进 verify dex，
     * 替换掉"assets/miaugu_cfg.txt 明文配置"方案，配置只存在于 dex 内。
     *
     * <p>说明：d8 生成的 dex 把带初始值的静态字段按声明顺序写入 encoded_array，
     * 数组条目 i 对应 class_data.static_fields[i]（数组只覆盖到最后一个有初始值的字段）。
     * 本方法按 DEX 规范解析 field_id_item（8 字节）与 encoded_value（VALUE_INT=0x04），
     * 原地覆写；若新值超出当前编码宽度，则重建 encoded_array 并搬迁到 map_list 之前，
     * 保证任意 int 值都能写入。</p>
     *
     * @param dex          verify dex 内容
     * @param className    目标类描述符，如 "Lload/tencent/lib/InjectActivator;"
     * @param fieldToValue 字段名 -> 新 int 值
     * @return patch 后的 dex（失败时返回原数组副本）
     */
    public static byte[] patchStaticInts(byte[] dex, String className,
                                         Map<String, Integer> fieldToValue) {
        if (dex == null || dex.length < 0x70 || fieldToValue == null || fieldToValue.isEmpty()) {
            return dex;
        }
        byte[] out = dex.clone();
        try {
            int dexSize = (int) readU32(out, 32);
            // --- 定位目标类的 class_def ---
            // DEX header 偏移：type_ids_size=64/off=68, field_ids_size=80/off=84,
            // method_ids_size=88/off=92, class_defs_size=96/off=100
            int typeIdsSize = (int) readU32(out, 64);
            int typeIdsOff = (int) readU32(out, 68);
            int classDefsSize = (int) readU32(out, 96);
            int classDefsOff = (int) readU32(out, 100);
            int fieldIdsSize = (int) readU32(out, 80);
            int fieldIdsOff = (int) readU32(out, 84);
            // 目标类在 type_ids 中的下标
            int targetTypeIdx = -1;
            for (int i = 0; i < typeIdsSize; i++) {
                int descIdx = (int) readU32(out, typeIdsOff + i * 4);
                String desc = readStringAtOffset(out, descIdx, dexSize);
                if (className.equals(desc)) {
                    targetTypeIdx = i;
                    break;
                }
            }
            if (targetTypeIdx < 0) {
                return out; // 类不存在，原样返回
            }
            // 找到该类的 class_def
            int classDataOff = -1;
            int staticValuesOff = -1;
            for (int i = 0; i < classDefsSize; i++) {
                int base = classDefsOff + i * 32;
                if ((int) readU32(out, base) == targetTypeIdx) {
                    classDataOff = (int) readU32(out, base + 24);
                    staticValuesOff = (int) readU32(out, base + 28);
                    break;
                }
            }
            if (classDataOff <= 0 || staticValuesOff <= 0) {
                return out; // 无 static_values（没有带初始值的静态字段）
            }
            // --- 解析 class_data 的 static_fields 顺序（field_idx 列表） ---
            int[] staticFieldIdx = readStaticFieldIdx(out, classDataOff, dexSize);
            if (staticFieldIdx == null || staticFieldIdx.length == 0) {
                return out;
            }
            // --- 解析 field_ids：字段名 -> field_idx ---
            // 目标字段名 -> 在 static_fields 里的位置
            Map<String, Integer> nameToPos = new java.util.HashMap<String, Integer>();
            for (int pos = 0; pos < staticFieldIdx.length; pos++) {
                int fidx = staticFieldIdx[pos];
                if (fidx < 0 || fidx >= fieldIdsSize) {
                    continue;
                }
                int fbase = fieldIdsOff + fidx * 8; // field_id_item 8 字节
                int fClass = readU16(out, fbase); // class_idx u2
                int fName = (int) readU32(out, fbase + 4); // name_idx u4
                if (fClass != targetTypeIdx) {
                    continue;
                }
                String fname = readStringAtOffset(out, fName, dexSize);
                if (fname != null) {
                    nameToPos.put(fname, pos);
                }
            }
            // --- 解析 static_values 的 encoded_array ---
            int p = staticValuesOff;
            long[] sizeRes = readUlebWithPos(out, p);
            int arrSize = (int) sizeRes[0];
            p = (int) sizeRes[1];
            // 数组大小可能小于 static_fields 总数（d8 只包含到最后一个有初始值的字段），
            // 但不可能大于字段总数。
            if (arrSize > staticFieldIdx.length) {
                return out;
            }
            // 逐个 encoded_value 解析，记录每个位置的值起始偏移、类型与宽度
            int[] valueOffsets = new int[arrSize];
            int[] valueTypes = new int[arrSize];
            int[] valueArgs = new int[arrSize];
            for (int i = 0; i < arrSize; i++) {
                valueOffsets[i] = p;
                int header = out[p++] & 0xff;
                int valueType = header & 0x1f;
                int valueArg = (header >> 5) & 0x07;
                valueTypes[i] = valueType;
                valueArgs[i] = valueArg;
                int byteCount = encodedValueSize(valueType, valueArg);
                if (byteCount < 0) {
                    return out; // 遇到无法跳过的复杂类型，放弃
                }
                p += byteCount;
            }
            // --- 替换目标字段的 int 值 ---
            boolean changed = false;
            boolean needRelocate = false;
            for (Map.Entry<String, Integer> e : fieldToValue.entrySet()) {
                Integer pos = nameToPos.get(e.getKey());
                if (pos == null || pos >= arrSize) {
                    continue;
                }
                int vo = valueOffsets[pos];
                if (valueTypes[pos] != 0x04) { // 只处理 VALUE_INT
                    continue;
                }
                int v = e.getValue();
                int byteCount = valueArgs[pos] + 1;
                // 检查新值能否放进当前编码宽度（有符号）
                long min = -(1L << (byteCount * 8 - 1));
                long max = (1L << (byteCount * 8 - 1)) - 1;
                if (v >= min && v <= max) {
                    for (int b = 0; b < byteCount; b++) {
                        out[vo + 1 + b] = (byte) ((v >> (8 * b)) & 0xff);
                    }
                    changed = true;
                } else {
                    needRelocate = true; // 放不下，需要扩展宽度并搬迁
                }
            }
            if (needRelocate) {
                out = relocateStaticValues(out, staticValuesOff,
                        nameToPos, fieldToValue);
                changed = true;
            }
            if (changed) {
                out = recomputeHeader(out);
            }
        } catch (Throwable ignored) {
            // 任何解析失败都不影响主流程，返回原 dex
        }
        return out;
    }

    /**
     * 重建并搬迁 encoded_array：把目标 int 字段统一扩成 4 字节写入，其余条目原样保留。
     * 新数组插到 map_list 之前，map_list 整体下移，保证 map_list 仍在文件末尾、结构合法。
     */
    private static byte[] relocateStaticValues(byte[] dex, int staticValuesOff,
                                               Map<String, Integer> nameToPos,
                                               Map<String, Integer> fieldToValue) {
        try {
            int dexSize = (int) readU32(dex, 32);
            int mapOff = (int) readU32(dex, 52);
            // 解析原数组
            int p = staticValuesOff;
            long[] r = readUlebWithPos(dex, p);
            int arrSize = (int) r[0];
            p = (int) r[1];
            // 记录每个条目的 (valueType, valueArg, value 起始偏移)
            int[] types = new int[arrSize];
            int[] args = new int[arrSize];
            int[] valOff = new int[arrSize];
            for (int i = 0; i < arrSize; i++) {
                valOff[i] = p;
                int header = dex[p++] & 0xff;
                types[i] = header & 0x1f;
                args[i] = (header >> 5) & 0x07;
                int bc = encodedValueSize(types[i], args[i]);
                if (bc < 0) {
                    return dex;
                }
                p += bc;
            }
            // 重建数组字节
            java.io.ByteArrayOutputStream bos = new java.io.ByteArrayOutputStream(64);
            bos.write(encodeUleb(arrSize));
            for (int i = 0; i < arrSize; i++) {
                int vt = types[i];
                int va = args[i];
                int vo = valOff[i];
                if (vt == 0x04) { // VALUE_INT
                    int v = readEncodedInt(dex, vo, va);
                    // 该字段是否要 patch
                    Integer pos = null;
                    for (Map.Entry<String, Integer> e : nameToPos.entrySet()) {
                        if (e.getValue() == i) {
                            pos = i;
                            break;
                        }
                    }
                    int newVal = v;
                    if (pos != null && fieldToValue.containsKey(nameOf(nameToPos, i))) {
                        newVal = fieldToValue.get(nameOf(nameToPos, i));
                    }
                    // 统一扩成 4 字节（arg=3）
                    bos.write(0x04 | (3 << 5));
                    for (int b = 0; b < 4; b++) {
                        bos.write((newVal >> (8 * b)) & 0xff);
                    }
                } else if (vt == 0x1e) { // VALUE_NULL
                    bos.write(0x1e);
                } else if (vt == 0x1f) { // VALUE_BOOLEAN（值在 valueArg）
                    bos.write(0x1f | (va << 5));
                } else { // VALUE_STRING 及其它简单类型：原样复制（字符串索引不随搬迁变化）
                    bos.write(dex[vo] & 0xff);
                    int bc = encodedValueSize(vt, va);
                    if (bc > 0) {
                        bos.write(dex, vo + 1, bc);
                    }
                }
            }
            byte[] newArray = bos.toByteArray();
            // 4 字节对齐（map_list 需要 4 字节对齐）
            int pad = (4 - (newArray.length % 4)) % 4;
            byte[] padded = new byte[newArray.length + pad];
            System.arraycopy(newArray, 0, padded, 0, newArray.length);
            // 在 map_list 之前插入，map_list 下移
            byte[] out = new byte[dex.length + padded.length];
            System.arraycopy(dex, 0, out, 0, mapOff);
            System.arraycopy(padded, 0, out, mapOff, padded.length);
            System.arraycopy(dex, mapOff, out, mapOff + padded.length, dex.length - mapOff);
            // 更新 header：static_values_off、map_off、file_size
            int newStaticValuesOff = mapOff;
            int newMapOff = mapOff + padded.length;
            writeU32(out, 32, out.length); // file_size
            writeU32(out, 52, newMapOff); // map_off
            // 更新 class_def.static_values_off
            int typeIdsSize = (int) readU32(out, 64);
            int typeIdsOff = (int) readU32(out, 68);
            int classDefsSize = (int) readU32(out, 96);
            int classDefsOff = (int) readU32(out, 100);
            int targetTypeIdx = -1;
            for (int i = 0; i < typeIdsSize; i++) {
                int di = (int) readU32(out, typeIdsOff + i * 4);
                if ("Lload/tencent/lib/InjectActivator;".equals(readStringAtOffset(out, di, out.length))) {
                    targetTypeIdx = i;
                    break;
                }
            }
            for (int i = 0; i < classDefsSize; i++) {
                int base = classDefsOff + i * 32;
                if ((int) readU32(out, base) == targetTypeIdx) {
                    writeU32(out, base + 28, newStaticValuesOff);
                    break;
                }
            }
            return out;
        } catch (Throwable t) {
            return dex;
        }
    }

    /** 读取 VALUE_INT 的当前值 */
    private static int readEncodedInt(byte[] d, int vo, int valueArg) {
        int bc = valueArg + 1;
        int v = 0;
        for (int b = 0; b < bc; b++) {
            v |= (d[vo + 1 + b] & 0xff) << (8 * b);
        }
        // 有符号扩展
        if (bc < 4 && (v & (1 << (bc * 8 - 1))) != 0) {
            v |= ~((1 << (bc * 8)) - 1);
        }
        return v;
    }

    /** 由位置反查字段名 */
    private static String nameOf(Map<String, Integer> nameToPos, int pos) {
        for (Map.Entry<String, Integer> e : nameToPos.entrySet()) {
            if (e.getValue() == pos) {
                return e.getKey();
            }
        }
        return null;
    }

    /**
     * 计算 encoded_value 的 value 字节数；无法确定时返回 -1。
     * 注意 DEX 规范：VALUE_INT=0x04、VALUE_STRING=0x17、VALUE_BOOLEAN=0x1f（值编码在 valueArg 里）。
     */
    private static int encodedValueSize(int valueType, int valueArg) {
        switch (valueType) {
            case 0x1e: // VALUE_NULL
            case 0x1f: // VALUE_BOOLEAN（值在 valueArg，无独立 value 字节）
                return 0;
            case 0x00: // VALUE_BYTE
                return 1;
            case 0x1c: // VALUE_ARRAY
            case 0x1d: // VALUE_ANNOTATION
                return -1; // 复杂类型，无法简单跳过
            default:
                return valueArg + 1;
        }
    }

    /** 读取 class_data 的 static_fields 的 field_idx 列表 */
    private static int[] readStaticFieldIdx(byte[] d, int off, int end) {
        try {
            int p = off;
            long[] r = readUlebWithPos(d, p);
            int staticSize = (int) r[0];
            p = (int) r[1];
            r = readUlebWithPos(d, p);
            int instanceSize = (int) r[0];
            p = (int) r[1];
            r = readUlebWithPos(d, p);
            int directSize = (int) r[0];
            p = (int) r[1];
            r = readUlebWithPos(d, p);
            int virtualSize = (int) r[0];
            p = (int) r[1];
            int[] idx = new int[staticSize];
            int prev = 0;
            for (int i = 0; i < staticSize; i++) {
                r = readUlebWithPos(d, p);
                prev += (int) r[0];
                p = (int) r[1];
                idx[i] = prev;
                r = readUlebWithPos(d, p); // access_flags
                p = (int) r[1];
            }
            return idx;
        } catch (Throwable t) {
            return null;
        }
    }

    /** 读取 string_ids[descIdx] 指向的字符串 */
    private static String readStringAtOffset(byte[] d, int descIdx, int dexSize) {
        try {
            int stringIdsSize = (int) readU32(d, 56);
            int stringIdsOff = (int) readU32(d, 60);
            if (descIdx < 0 || descIdx >= stringIdsSize) {
                return null;
            }
            int dataOff = (int) readU32(d, stringIdsOff + descIdx * 4);
            DexString ds = readStringAt(d, dataOff, dexSize);
            return ds == null ? null : ds.value;
        } catch (Throwable t) {
            return null;
        }
    }

    /**
     * 打补丁 <clinit> 里静态 int 字段的 const 立即数（d8/dx 生成的 dex 把字段初始值
     * 放在 <clinit> 的 "const vX, imm; sput vX, field" 指令对里，static_values 为空）。
     * 用于把 APP_ID/NOTICE_ID/SHOP_ID/HEART_TIME 等整数配置直接写进 verify dex。
     *
     * @param dex          verify dex 内容
     * @param className    目标类描述符，如 "Lload/tencent/lib/InjectActivator;"
     * @param fieldToValue 字段名 -> 新 int 值
     * @return patch 后的 dex（失败时返回原数组副本）
     */
    public static byte[] patchClinitInts(byte[] dex, String className,
                                         Map<String, Integer> fieldToValue) {
        if (dex == null || dex.length < 0x70 || fieldToValue == null || fieldToValue.isEmpty()) {
            return dex;
        }
        byte[] out = dex.clone();
        try {
            int dexSize = (int) readU32(out, 32);
            int typeIdsSize = (int) readU32(out, 64);
            int typeIdsOff = (int) readU32(out, 68);
            int classDefsSize = (int) readU32(out, 96);
            int classDefsOff = (int) readU32(out, 100);
            int methodIdsSize = (int) readU32(out, 88);
            int methodIdsOff = (int) readU32(out, 92);
            int fieldIdsSize = (int) readU32(out, 80);
            int fieldIdsOff = (int) readU32(out, 84);

            // 目标类在 type_ids 中的下标
            int targetTypeIdx = -1;
            for (int i = 0; i < typeIdsSize; i++) {
                int descIdx = (int) readU32(out, typeIdsOff + i * 4);
                if (className.equals(readStringAtOffset(out, descIdx, dexSize))) {
                    targetTypeIdx = i;
                    break;
                }
            }
            if (targetTypeIdx < 0) {
                return out;
            }
            // 找到该类的 class_def
            int classDataOff = -1;
            for (int i = 0; i < classDefsSize; i++) {
                int base = classDefsOff + i * 32;
                if ((int) readU32(out, base) == targetTypeIdx) {
                    classDataOff = (int) readU32(out, base + 24);
                    break;
                }
            }
            if (classDataOff <= 0) {
                return out;
            }
            // 解析 class_data：跳过 static/instance fields，读 direct_methods
            int p = classDataOff;
            long[] r = readUlebWithPos(out, p);
            int staticSize = (int) r[0];
            p = (int) r[1];
            r = readUlebWithPos(out, p);
            int instanceSize = (int) r[0];
            p = (int) r[1];
            r = readUlebWithPos(out, p);
            int directSize = (int) r[0];
            p = (int) r[1];
            r = readUlebWithPos(out, p);
            int virtualSize = (int) r[0];
            p = (int) r[1];
            // 跳过 static_fields 和 instance_fields（各含 field_idx_diff + access_flags 两个 uleb）
            for (int i = 0; i < staticSize + instanceSize; i++) {
                r = readUlebWithPos(out, p);
                p = (int) r[1];
                r = readUlebWithPos(out, p);
                p = (int) r[1];
            }
            // 遍历 direct_methods，找 <clinit>
            int prevMethod = 0;
            for (int i = 0; i < directSize; i++) {
                r = readUlebWithPos(out, p);
                prevMethod += (int) r[0];
                p = (int) r[1];
                r = readUlebWithPos(out, p); // access_flags
                p = (int) r[1];
                r = readUlebWithPos(out, p); // code_off
                long codeOff = r[0];
                p = (int) r[1];
                int midx = prevMethod;
                if (midx >= 0 && midx < methodIdsSize) {
                    int mbase = methodIdsOff + midx * 8; // method_id_item 8 字节
                    int mName = (int) readU32(out, mbase + 4); // name_idx u4
                    if ("<clinit>".equals(readStringAtOffset(out, mName, dexSize))
                            && codeOff > 0 && codeOff < dexSize) {
                        patchClinitCode(out, (int) codeOff, dexSize,
                                targetTypeIdx, fieldIdsSize, fieldIdsOff, fieldToValue);
                    }
                }
            }
            out = recomputeHeader(out);
        } catch (Throwable ignored) {
            // 任何解析失败都不影响主流程，返回原 dex
        }
        return out;
    }

    /** 解析 <clinit> 的 code_item，替换 const+sput 指令对里的立即数 */
    private static void patchClinitCode(byte[] d, int codeOff, int dexSize,
                                        int targetTypeIdx, int fieldIdsSize, int fieldIdsOff,
                                        Map<String, Integer> fieldToValue) {
        // code_item: registers_size(2) ins_size(2) outs_size(2) tries_size(2)
        //            debug_info_off(4) insns_size(4) insns[insns_size]
        if (codeOff + 16 > dexSize) {
            return;
        }
        int insnsSize = (int) readU32(d, codeOff + 12);
        int insnsOff = codeOff + 16;
        if (insnsOff + insnsSize * 2L > dexSize) {
            return;
        }
        // 第一遍：记录每个指令的 (offset, opcode, regA, imm, fieldIdx)
        int n = insnsSize; // code units
        int pos = 0;
        int[] insnOffset = new int[insnsSize]; // 指令起始 code unit 偏移
        int[] insnOpcode = new int[insnsSize];
        int[] insnRegA = new int[insnsSize];
        int[] insnImm = new int[insnsSize];
        int[] insnField = new int[insnsSize];
        int count = 0;
        while (pos < n) {
            int off = pos;
            int cu0 = readU16(d, insnsOff + pos * 2);
            int opcode = cu0 & 0xff;
            int len = OPCODE_LEN[opcode];
            if (len <= 0) {
                len = 1; // 未知指令按 1 处理，避免死循环
            }
            if (count < insnsSize) {
                insnOffset[count] = off;
                insnOpcode[count] = opcode;
                insnRegA[count] = -1;
                insnImm[count] = 0;
                insnField[count] = -1;
                // 解析寄存器与立即数（仅关心的指令）
                switch (opcode) {
                    case 0x12: // const/4 vA, #+B (11n)
                        insnRegA[count] = (cu0 >> 8) & 0x0f;
                        insnImm[count] = (cu0 >> 12) & 0x0f;
                        if ((insnImm[count] & 0x8) != 0) {
                            insnImm[count] -= 0x10; // 符号扩展
                        }
                        break;
                    case 0x13: // const/16 vAA, #+BBBB (21s)
                        insnRegA[count] = (cu0 >> 8) & 0xff;
                        insnImm[count] = (short) readU16(d, insnsOff + (pos + 1) * 2);
                        break;
                    case 0x14: // const vAA, #+BBBBBBBB (31i)
                        insnRegA[count] = (cu0 >> 8) & 0xff;
                        insnImm[count] = (int) readU32(d, insnsOff + (pos + 1) * 2);
                        break;
                    case 0x15: // const/high16 vAA, #+BBBB0000 (21h)
                        insnRegA[count] = (cu0 >> 8) & 0xff;
                        insnImm[count] = readU16(d, insnsOff + (pos + 1) * 2) << 16;
                        break;
                    default:
                        if (opcode >= 0x67 && opcode <= 0x6d) { // sput/sput-wide/... 21c
                            insnRegA[count] = (cu0 >> 8) & 0xff;
                            insnField[count] = readU16(d, insnsOff + (pos + 1) * 2);
                        }
                        break;
                }
                count++;
            }
            pos += len;
        }
        // 第二遍：对每个 sput 目标字段，往前找最近的 const 并替换
        for (int i = 0; i < count; i++) {
            if (insnOpcode[i] < 0x67 || insnOpcode[i] > 0x6d || insnField[i] < 0) {
                continue;
            }
            int fidx = insnField[i];
            if (fidx >= fieldIdsSize) {
                continue;
            }
            int fbase = fieldIdsOff + fidx * 8; // field_id_item 8 字节
            int fClass = readU16(d, fbase); // class_idx u2
            int fName = (int) readU32(d, fbase + 4); // name_idx u4
            if (fClass != targetTypeIdx) {
                continue;
            }
            String fname = readStringAtOffset(d, fName, dexSize);
            if (fname == null || !fieldToValue.containsKey(fname)) {
                continue;
            }
            int newVal = fieldToValue.get(fname);
            int reg = insnRegA[i];
            // 往前找最近的给同一寄存器赋值的 const 指令
            for (int j = i - 1; j >= 0; j--) {
                int op = insnOpcode[j];
                if (op >= 0x12 && op <= 0x15 && insnRegA[j] == reg) {
                    writeConst(d, insnsOff + insnOffset[j] * 2, op, newVal);
                    break;
                }
                // 遇到会修改该寄存器的其它指令则停止（保守：只认紧邻的 const）
                if (op != 0x00 && op != 0x0a && op != 0x0c) {
                    break;
                }
            }
        }
    }

    /** 按原指令格式写回 const 立即数；若新值超出该格式表示范围则跳过（保持 dex 有效） */
    private static void writeConst(byte[] d, int off, int opcode, int val) {
        switch (opcode) {
            case 0x12: { // const/4：-8..7
                if (val < -8 || val > 7) {
                    return;
                }
                int cu0 = readU16(d, off);
                cu0 = (cu0 & 0x0fff) | ((val & 0x0f) << 12);
                writeU16(d, off, cu0);
                break;
            }
            case 0x13: { // const/16：-32768..32767
                if (val < Short.MIN_VALUE || val > Short.MAX_VALUE) {
                    return;
                }
                writeU16(d, off + 2, val & 0xffff);
                break;
            }
            case 0x14: { // const：任意 32 位
                writeU32(d, off + 2, val);
                break;
            }
            case 0x15: { // const/high16：高 16 位
                if ((val & 0xffff) != 0) {
                    return;
                }
                writeU16(d, off + 2, (val >>> 16) & 0xffff);
                break;
            }
            default:
                break;
        }
    }

    /** DEX 指令长度表（code units），按 opcode 索引；0 表示未知 */
    private static final int[] OPCODE_LEN = buildOpcodeLen();

    private static int[] buildOpcodeLen() {
        int[] L = new int[256];
        java.util.Arrays.fill(L, 1);
        // 2 code units
        int[] two = {0x02, 0x05, 0x13, 0x15, 0x16, 0x19, 0x1a, 0x1c, 0x1f, 0x20,
                0x22, 0x29, 0x2b, 0x2c, 0x32, 0x33, 0x34, 0x35, 0x36, 0x37,
                0x38, 0x39, 0x3a, 0x3b, 0x3c, 0x3d, 0x44, 0x45, 0x46, 0x47,
                0x48, 0x49, 0x4a, 0x4b, 0x4c, 0x4d, 0x4e, 0x4f, 0x50, 0x51,
                0x52, 0x53, 0x54, 0x55, 0x56, 0x57, 0x58, 0x59, 0x5a, 0x5b,
                0x5c, 0x5d, 0x5e, 0x5f, 0x60, 0x61, 0x62, 0x63, 0x64, 0x65,
                0x66, 0x67, 0x68, 0x69, 0x6a, 0x6b, 0x6c, 0x6d, 0x90, 0x91,
                0x92, 0x93, 0x94, 0x95, 0x96, 0x97, 0x98, 0x99, 0x9a, 0x9b,
                0x9c, 0x9d, 0x9e, 0x9f, 0xa0, 0xa1, 0xa2, 0xa3, 0xa4, 0xa5,
                0xa6, 0xa7, 0xa8, 0xa9, 0xaa, 0xab, 0xac, 0xad, 0xae, 0xaf,
                0xd0, 0xd1, 0xd2, 0xd3, 0xd4, 0xd5, 0xd6, 0xd7, 0xd8, 0xd9,
                0xda, 0xdb, 0xdc, 0xdd, 0xde, 0xdf, 0xe0, 0xe1, 0xe2};
        for (int o : two) {
            L[o] = 2;
        }
        // 3 code units
        int[] three = {0x03, 0x06, 0x09, 0x14, 0x17, 0x1b, 0x23, 0x24, 0x25,
                0x26, 0x2a, 0x2d, 0x2e, 0x2f, 0x30, 0x31, 0x6e, 0x6f, 0x70,
                0x71, 0x72, 0x74, 0x75, 0x76, 0x77, 0x78, 0xfd};
        for (int o : three) {
            L[o] = 3;
        }
        // 5 code units
        L[0x18] = 5; // const-wide
        // 4 code units
        L[0xfa] = 4; // invoke-polymorphic
        L[0xfb] = 4; // invoke-polymorphic/range
        return L;
    }

    private static int readU16(byte[] d, int off) {
        return (d[off] & 0xff) | ((d[off + 1] & 0xff) << 8);
    }

    private static void writeU16(byte[] d, int off, int v) {
        d[off] = (byte) (v & 0xff);
        d[off + 1] = (byte) ((v >> 8) & 0xff);
    }

    private static void writeU32(byte[] d, int off, int v) {
        d[off] = (byte) (v & 0xff);
        d[off + 1] = (byte) ((v >> 8) & 0xff);
        d[off + 2] = (byte) ((v >> 16) & 0xff);
        d[off + 3] = (byte) ((v >> 24) & 0xff);
    }

    /**
     * 重算并写回 dex header 的 checksum(字节8-11, Adler-32 over data[12..])
     * 与 signature(字节12-31, SHA-1 over data[32..])。
     * 必须在任何内容改动后调用，否则 APK 安装/加载时 dex 完整性校验失败。
     */
    private static byte[] recomputeHeader(byte[] d) {
        try {
            // signature = SHA-1 over [32..len)
            java.security.MessageDigest sha = java.security.MessageDigest.getInstance("SHA-1");
            sha.update(d, 32, d.length - 32);
            byte[] sig = sha.digest();
            System.arraycopy(sig, 0, d, 12, 20);
            // checksum = Adler-32 over [12..len)；注意 DEX checksum 以小端存储
            java.util.zip.Adler32 ad = new java.util.zip.Adler32();
            ad.update(d, 12, d.length - 12);
            long c = ad.getValue();
            d[8] = (byte) (c & 0xff);
            d[9] = (byte) ((c >> 8) & 0xff);
            d[10] = (byte) ((c >> 16) & 0xff);
            d[11] = (byte) ((c >> 24) & 0xff);
        } catch (Throwable ignored) {
        }
        return d;
    }

    private static final class DexString {
        String value;
        byte[] mutf8;
        int blockLen;
    }

    /** 读取偏移处的 string_data_item，返回 MUTF-8 字节、块长度与字符串值 */
    private static DexString readStringAt(byte[] d, int off, int end) {
        int p = off;
        long[] r = readUlebWithPos(d, p);
        long utf16Len = r[0];
        p = (int) r[1];
        int start = p;
        while (p < end && d[p] != 0) {
            p++;
        }
        if (p >= end) {
            return null;
        }
        DexString ds = new DexString();
        ds.mutf8 = java.util.Arrays.copyOfRange(d, start, p);
        ds.blockLen = p - off + 1; // 含结尾 0x00
        try {
            ds.value = new String(ds.mutf8, "UTF-8");
        } catch (Exception e) {
            ds.value = "";
        }
        return ds;
    }

    private static long[] readUlebWithPos(byte[] d, int p) {
        long result = 0;
        int shift = 0;
        while (true) {
            int b = d[p++] & 0xff;
            result |= (long) (b & 0x7f) << shift;
            if ((b & 0x80) == 0) {
                break;
            }
            shift += 7;
        }
        return new long[]{result, p};
    }

    private static long readU32(byte[] d, int off) {
        return (long) (d[off] & 0xff)
                | ((long) (d[off + 1] & 0xff) << 8)
                | ((long) (d[off + 2] & 0xff) << 16)
                | ((long) (d[off + 3] & 0xff) << 24);
    }

    private static byte[] encodeUleb(int v) {
        java.io.ByteArrayOutputStream b = new java.io.ByteArrayOutputStream(4);
        do {
            int x = v & 0x7f;
            v >>>= 7;
            if (v != 0) {
                x |= 0x80;
            }
            b.write(x);
        } while (v != 0);
        return b.toByteArray();
    }

    private static byte[] encodeMutf8(String s) {
        try {
            java.io.ByteArrayOutputStream b = new java.io.ByteArrayOutputStream(s.length() * 2 + 2);
            for (int i = 0; i < s.length(); i++) {
                char c = s.charAt(i);
                int cp = c;
                if (Character.isHighSurrogate(c) && i + 1 < s.length()
                        && Character.isLowSurrogate(s.charAt(i + 1))) {
                    cp = Character.toCodePoint(c, s.charAt(i + 1));
                    i++;
                }
                if (cp <= 0x7F) {
                    b.write(cp);
                } else if (cp <= 0x7FF) {
                    b.write(0xC0 | ((cp >> 6) & 0x1F));
                    b.write(0x80 | (cp & 0x3F));
                } else if (cp <= 0xFFFF) {
                    b.write(0xE0 | ((cp >> 12) & 0x0F));
                    b.write(0x80 | ((cp >> 6) & 0x3F));
                    b.write(0x80 | (cp & 0x3F));
                } else {
                    b.write(0xF0 | ((cp >> 18) & 0x07));
                    b.write(0x80 | ((cp >> 12) & 0x3F));
                    b.write(0x80 | ((cp >> 6) & 0x3F));
                    b.write(0x80 | (cp & 0x3F));
                }
            }
            return b.toByteArray();
        } catch (Exception e) {
            return s.getBytes(java.nio.charset.StandardCharsets.UTF_8);
        }
    }
}