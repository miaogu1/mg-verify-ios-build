package com.miaugu.injector.engine;

import java.io.File;
import java.io.IOException;
import java.io.RandomAccessFile;

/**
 * 纯 Java 的 APK 对齐自检（等价于 {@code zipalign -c 4 xxx.apk}）。
 *
 * <p>注入器是手机端 App，真机没有 zipalign 可执行文件，无法调用系统命令，
 * 因此这里手写一个 zip 结构解析器，逐条目核对：</p>
 * <ul>
 *   <li><b>必须 STORED 的条目</b>（.so、Android 11+ 的 resources.arsc）：data 起始偏移必须 4 字节对齐；
 *       resources.arsc 若被 DEFLATED 压缩，Android 11+ 直接拒绝安装（-124），也一并报出。</li>
 *   <li>所有 STORED 条目的 data 偏移 {@code %4==0}，否则与
 *       {@code zipalign -c} 的 BAD 结论一致。</li>
 * </ul>
 *
 * <p>纯读不写，与官方 zipalign 校验标准对齐。用它作为重打包后的自检，能在
 * 「装到真机才发现损坏」之前把问题拦下来。</p>
 */
public final class ZipAlignVerifier {

    private ZipAlignVerifier() {
    }

    public static final int ALIGNMENT = 4;

    /** 校验结果：ok=false 时 message 描述哪个条目不对齐/未压缩。 */
    public static final class Result {
        public boolean ok;
        public String message;

        Result(boolean ok, String message) {
            this.ok = ok;
            this.message = message;
        }
    }

    /**
     * 校验一个 APK 的 4 字节对齐。
     *
     * @return ok=true 表示全部通过（等价 zipalign -c 成功）；
     *         ok=false 表示存在未对齐/未按要求压缩的条目。
     */
    public static Result verify(File apk) throws IOException {
        RandomAccessFile raf = new RandomAccessFile(apk, "r");
        try {
            // ---- 1. 定位 End Of Central Directory ----
            long eocd = findEocd(raf);
            // 读 EOCD: signature[4] disk[2] cdDisk[2] dskEntries[2] total[2]
            //         cdSize[4] cdOffset[4] commentLen[2]
            long cdOffset = readU4(raf, eocd + 16);
            long cdSize = readU4(raf, eocd + 12);
            long totalEntries = readU2(raf, eocd + 10);
            if (totalEntries == 0) {
                return new Result(true, "空 zip：无条目");
            }

            // ---- 2. 遍历 Central Directory ----
            long p = cdOffset;
            int checked = 0;
            StringBuilder bad = new StringBuilder();
            for (int i = 0; i < totalEntries; i++) {
                long sig = readU4(raf, p);
                if (sig != 0x02014b50L) {
                    // 越界/损坏，报错而不是继续
                    return new Result(false, "central directory 损坏(期望0x02014b50 得到0x"
                            + Long.toHexString(sig) + ") 偏移=" + p);
                }
                // CD header: sig[4] verMade[2] verNeed[2] flags[2]
                //  method[2]@12 time[2]@14 date[2]@16 crc[4]@18
                //  csize[4]@22 usize[4]@26 nameLen[2]@28 extraLen[2]@30 commentLen[2]@32
                //  diskStart[2]@34 intAttr[2]@36 extAttr[4]@38 localOffset[4]@42 name@46
                int method = (int) readU2(raf, p + 10);
                int nameLen = (int) readU2(raf, p + 28);
                int extraLen = (int) readU2(raf, p + 30);
                int commentLen = (int) readU2(raf, p + 32);
                long localOffset = readU4(raf, p + 42);
                String name = readName(raf, p + 46, nameLen);
                long cdEntrySize = 46L + nameLen + extraLen + commentLen;

                if (isStored(name)) {
                    if (method != java.util.zip.ZipEntry.STORED) {
                        bad.append("必须未压缩却压缩: ").append(name).append("\n");
                    }
                    long dataStart = localDataOffset(raf, name, localOffset);
                    if ((dataStart % ALIGNMENT) != 0) {
                        bad.append("未对齐(offset=").append(dataStart).append("): ").append(name).append("\n");
                    }
                    checked++;
                }

                p += cdEntrySize;
            }
            if (bad.length() > 0) {
                return new Result(false, "对齐自检发现 " + checked + " 个 STORED 条目存在问题:\n" + bad.toString().trim());
            }
            return new Result(true, "对齐自检通过，共检查 " + checked + " 个 STORED 条目，全部 4 字节对齐");
        } finally {
            raf.close();
        }
    }

    /** 判断必须 STORED（未压缩）+ 4 字节对齐的条目。 */
    private static boolean isStored(String name) {
        if (name == null) {
            return false;
        }
        String lower = name.toLowerCase(java.util.Locale.ROOT);
        if (lower.startsWith("lib/") && lower.endsWith(".so")) {
            return true;
        }
        // Android 11+(targetSdk>=30) 强制 resources.arsc 未压缩且对齐
        return "resources.arsc".equals(lower);
    }

    /** 计算某条目的 local header 之后 data 起始偏移。 */
    private static long localDataOffset(RandomAccessFile raf, String name, long localOffset)
            throws IOException {
        // local header: sig[4] verNeed[2] flags[2] method[2] time[2] date[2]
        //               crc[4] csize[4] usize[4] nameLen[2] extraLen[2]  -> 30 bytes
        long nameLen = readU2(raf, localOffset + 26);
        long extraLen = readU2(raf, localOffset + 28);
        return localOffset + 30 + nameLen + extraLen;
    }

    /** 从文件尾反向扫描 EOCD 签名 0x06054b50（兼容所有 comment 长度）。 */
    private static long findEocd(RandomAccessFile raf) throws IOException {
        long len = raf.length();
        if (len < 22) {
            throw new IOException("文件过小，无法定位 EOCD");
        }
        // 最多回看 12 + 65535 字节（EOCD 本身22 + comment 最大65535）
        long window = Math.min(len, 65535L + 22L);
        long start = len - window;
        byte[] buf = new byte[(int) window];
        raf.seek(start);
        raf.readFully(buf);
        // 反向找 0x50 0x4b 0x05 0x06
        for (int i = buf.length - 4; i >= 0; i--) {
            if (buf[i] == 0x50 && buf[i + 1] == 0x4b
                    && buf[i + 2] == 0x05 && buf[i + 3] == 0x06) {
                return start + i;
            }
        }
        throw new IOException("未找到 EOCD 签名，apk 可能损坏");
    }

    private static long readU4(RandomAccessFile raf, long off) throws IOException {
        raf.seek(off);
        return readLE(raf, 4);
    }

    private static long readU2(RandomAccessFile raf, long off) throws IOException {
        raf.seek(off);
        return readLE(raf, 2);
    }

    private static long readLE(RandomAccessFile raf, int n) throws IOException {
        long v = 0;
        for (int i = 0; i < n; i++) {
            v |= ((long) (raf.readUnsignedByte())) << (8 * i);
        }
        return v;
    }

    private static String readName(RandomAccessFile raf, long off, int len) throws IOException {
        raf.seek(off);
        byte[] b = new byte[len];
        raf.readFully(b);
        return new String(b, "UTF-8");
    }
}